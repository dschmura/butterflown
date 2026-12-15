class StoredFile < ApplicationRecord
  # Where ffmpeg and ffprobe run for a recording: the media cell when it is on, a bounded child elsewhere, never in
  # production's web or job process. See /docs/developer/stored-files.
  module MediaTools
    Refused = StoredFile::Cleaning::Refused
    # The cell operations' own deadlines, so a local run is stopped where the cell would stop it.
    DEADLINE = 880
    PROBE_DEADLINE = 60
    TOOLS = %w[ffmpeg ffprobe].freeze
    COMMAND = "hotcell/media/operations/stored_files_media_command.rb"
    CELL_REFUSALS = [ ::HotCell::Codes::DEADLINE, ::HotCell::Codes::MEMORY, ::HotCell::Codes::FSIZE ].freeze
    READ_LIMIT = 1024**2
    FILE_SIZE = 600 * 1024**2
    # The cell's own memory ceiling, as the data limit it uses (never RLIMIT_AS, which fails ffmpeg's large mappings); Linux only.
    MEMORY = RUBY_PLATFORM.include?("linux") ? { rlimit_data: 2048 * 1024**2 } : {}
    OPEN_FILES = Process.const_defined?(:RLIMIT_NOFILE) ? { rlimit_nofile: 64 } : {}

    module_function

    def available?
      StoredFiles::HotCell::Media::Probe.enabled? || (!Rails.env.production? && TOOLS.all? { executable(it) })
    end

    # HDR video tonemaps through zscale, which needs an ffmpeg built with zimg: the cell's Debian one has it, Homebrew's
    # default does not. A local ffmpeg's answer is kept for the process; a failed run is not. See /docs/developer/stored-files.
    def tonemapping?
      return true if StoredFiles::HotCell::Media::Ffmpeg.enabled?
      return false if Rails.env.production?

      binary = executable("ffmpeg") or return false
      (@zscale ||= {}).fetch(binary) { lists_zscale?(binary).tap { |answer| @zscale[binary] = answer unless answer.nil? } } || false
    end

    # nil when ffmpeg could not answer, so the next call asks again.
    def lists_zscale?(binary)
      run(binary, %w[-hide_banner -filters], PROBE_DEADLINE).match?(/^\s*\S+\s+zscale\s/)
    rescue Refused
      nil
    end

    # The fields cleaning reads from ffprobe's report, as the cell answers them: a Hash with string keys.
    def probe(path)
      if StoredFiles::HotCell::Media::Probe.enabled?
        in_cell { File.open(path, "rb") { |source| StoredFiles::HotCell::Media::Probe.perform_in_hotcell([ source ], []).to_h.deep_stringify_keys } }
      else
        refuse_in_production
        local("ffprobe", PROBE_DEADLINE) { |command, run| command.answered(JSON.parse(run.call(command.probe(path)), allow_duplicate_key: true)) }
      end
    end

    # Writes the cleaned recording to output_path. The args are checked by the cell's own rules wherever they run.
    def ffmpeg(source_path, output_path, args, seek: nil)
      if StoredFiles::HotCell::Media::Ffmpeg.enabled?
        in_cell do
          File.open(source_path, "rb") { |source| File.open(output_path, "wb") { StoredFiles::HotCell::Media::Ffmpeg.perform_in_hotcell([ source ], [ it ], { args:, seek: }.compact) } }
        end
        nil
      else
        refuse_in_production
        local("ffmpeg", DEADLINE) { |command, run| run.call(command.ffmpeg(source_path, output_path, args, seek:)) }
        nil
      end
    end

    # A deadline or a resource limit in the cell is the file's size, as it is for a drawing; any other transient failure is retried.
    def in_cell
      yield
    rescue ::HotCell::PermanentFailure, ::HotCell::TransientFailure => error
      cause = error.try(:hot_cell_failure)&.cause
      raise Refused.new(:too_large, deadline: true) if cause == ::HotCell::Codes::DEADLINE
      raise Refused.new(:too_large) if CELL_REFUSALS.include?(cause)
      raise Refused.new(:not_allowed) if error.is_a?(::HotCell::PermanentFailure)

      raise
    end

    # The binary is found before the command file is read, and a build without hotcell/ refuses as a missing tool.
    # The cell's own rules refuse a bad argument or an unusable answer; here that is the refusal the cell's would be.
    def local(tool, deadline)
      binary = executable(tool) or raise Refused.new(:media_tool_missing)
      command = loaded_command
      begin
        yield command, ->(arguments) { run(binary, arguments, deadline) }
      rescue command::Refusal, JSON::ParserError
        raise Refused.new(:not_allowed)
      end
    end

    def refuse_in_production
      raise Refused.new(:media_cell_off) if Rails.env.production?
    end

    # The same file the cell loads, read here only where a child runs, so production never needs it.
    def loaded_command
      require Rails.root.join(COMMAND).to_s
      ::StoredFilesMediaCommand
    rescue LoadError
      raise Refused.new(:media_tool_missing)
    end

    # No environment, its own process group, and killed with that group at the deadline.
    def run(binary, arguments, deadline)
      Open3.popen3({}, binary, *arguments, unsetenv_others: true, pgroup: true, rlimit_cpu: deadline * Etc.nprocessors, rlimit_fsize: FILE_SIZE, **MEMORY, **OPEN_FILES) do |stdin, stdout, stderr, waiter|
        stdin.close
        readers = [ drain(stdout, READ_LIMIT), drain(stderr, 0) ]
        finished = join_or_kill(waiter, deadline)
        raise Refused.new(:too_large, deadline: true) unless finished
        raise Refused.new(:too_large) if waiter.value.termsig == Signal.list.fetch("XFSZ")
        raise Refused.new(:not_allowed) unless waiter.value.success?

        readers.first.value
      end
    end

    # Keeps the first bytes and discards the rest without stopping the tool, as the cell does, so memory stays bounded.
    def drain(stream, keep)
      Thread.new do
        Thread.current.report_on_exception = false
        buffer = +""
        while (chunk = stream.read(16 * 1024))
          buffer << chunk.byteslice(0, keep - buffer.bytesize) if buffer.bytesize < keep
        end
        buffer
      rescue IOError
        buffer
      end
    end

    def join_or_kill(waiter, deadline)
      finished = waiter.join(deadline)
    ensure
      kill(waiter) unless finished
    end

    def kill(waiter)
      Process.kill("KILL", -waiter.pid)
    rescue Errno::ESRCH
      nil
    end

    # A path, so the child needs no PATH of its own.
    def executable(tool)
      ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).map { File.join(it, tool) }.find { File.file?(it) && File.executable?(it) }
    end

    private_class_method :lists_zscale?, :in_cell, :local, :refuse_in_production, :loaded_command, :run, :drain, :join_or_kill, :kill, :executable
  end
end
