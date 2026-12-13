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
    # The cell's own memory ceiling; Linux only, as macOS refuses RLIMIT_AS.
    MEMORY = RUBY_PLATFORM.include?("linux") ? { rlimit_as: 2048 * 1024**2 } : {}
    OPEN_FILES = Process.const_defined?(:RLIMIT_NOFILE) ? { rlimit_nofile: 64 } : {}

    module_function

    def available?
      StoredFiles::HotCell::Media::Probe.enabled? || (!Rails.env.production? && TOOLS.all? { executable(it) })
    end

    # The fields cleaning reads from ffprobe's report, as the cell answers them: a Hash with string keys.
    def probe(path)
      if StoredFiles::HotCell::Media::Probe.enabled?
        in_cell { File.open(path, "rb") { |source| StoredFiles::HotCell::Media::Probe.perform_in_hotcell([ source ], []).to_h.deep_stringify_keys } }
      else
        refuse_in_production
        local("ffprobe", PROBE_DEADLINE) { |command, run| command.answered(JSON.parse(run.call(command.probe(path)))) }
      end
    end

    # Writes the cleaned recording to output_path. The args are checked by the cell's own rules wherever they run.
    def ffmpeg(source_path, output_path, args)
      if StoredFiles::HotCell::Media::Ffmpeg.enabled?
        in_cell do
          File.open(source_path, "rb") { |source| File.open(output_path, "wb") { StoredFiles::HotCell::Media::Ffmpeg.perform_in_hotcell([ source ], [ it ], { args: }) } }
        end
        nil
      else
        refuse_in_production
        local("ffmpeg", DEADLINE) { |command, run| run.call(command.ffmpeg(source_path, output_path, args)) }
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

    # No environment, its own process group, and killed with that group at the deadline or past READ_LIMIT of output.
    def run(binary, arguments, deadline)
      Open3.popen3({}, binary, *arguments, unsetenv_others: true, pgroup: true, rlimit_cpu: deadline * Etc.nprocessors, rlimit_fsize: FILE_SIZE, **MEMORY, **OPEN_FILES) do |stdin, stdout, stderr, waiter|
        stdin.close
        flooded = Queue.new
        readers = [ stdout, stderr ].map { |stream| drain(stream, waiter, flooded) }
        finished = join_or_kill(waiter, deadline)
        raise Refused.new(:not_allowed) unless flooded.empty?
        raise Refused.new(:too_large, deadline: true) unless finished
        raise Refused.new(:not_allowed) unless waiter.value.success?

        readers.first.value
      end
    end

    # Reads no more than READ_LIMIT: a tool that prints past it is killed and the run refused.
    def drain(stream, waiter, flooded)
      Thread.new do
        Thread.current.report_on_exception = false
        buffer = +""
        while (chunk = stream.read(16 * 1024))
          buffer << chunk
          next if buffer.bytesize <= READ_LIMIT

          flooded << true
          kill(waiter)
          break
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

    private_class_method :in_cell, :local, :refuse_in_production, :loaded_command, :run, :drain, :join_or_kill, :kill, :executable
  end
end
