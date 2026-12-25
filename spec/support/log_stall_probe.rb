# Temporary, for #84: reports any log write that takes over a second, and what the kernel was waiting for.
module LogStallProbe
  WRITING = {}
  STALLED = {}
  class << self; attr_accessor :example; end

  def write(...)
    WRITING[Thread.current] = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    super
  ensure
    began = WRITING.delete(Thread.current)
    if (seen = STALLED.delete(Thread.current))
      warn "LOG-STALL ended after #{(Process.clock_gettime(Process::CLOCK_MONOTONIC) - began).round(1)}s\n#{seen}"
    end
  end

  def self.look(thread, seconds)
    task = "/proc/self/task/#{thread.native_thread_id}"
    call, fd = File.read("#{task}/syscall").split.first(2)
    file = File.readlink("/proc/self/fd/#{fd.hex}") if call == "1"
    kernel = `sudo -n cat /proc/#{Process.pid}/task/#{thread.native_thread_id}/stack 2>&1`
    busy = `ps -eo stat,pid,etimes,wchan:32,args | grep '^D' | cut -c1-150`
    memory = File.readlines("/proc/meminfo").grep(/Dirty|Writeback:|MemAvailable/).join(" ").squeeze(" ").delete("\n")
    "LOG-STALL at #{Time.now.utc.strftime("%T.%L")} for #{seconds.round(1)}s so far, during: #{example}\n" \
      "  ruby: #{thread.backtrace.to_a.first}\n  call: #{call} on #{file} (#{File.size(file) if file && File.exist?(file)} bytes)\n" \
      "  #{memory}\n  #{File.read("/proc/pressure/io").lines.first}  waiting on the disk:\n#{busy}  kernel:\n#{kernel}"
  rescue StandardError => unreadable
    "LOG-STALL could not look: #{unreadable.class} #{unreadable.message}"
  end

  def self.watch
    Thread.new do
      loop do
        sleep 0.25
        now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        WRITING.to_a.each do |thread, began|
          STALLED[thread] ||= look(thread, now - began) if began && now - began > 1
        end
      end
    end
  end
end

if ENV["CI"].present? && File.directory?("/proc/self/task")
  Logger::LogDevice.prepend(LogStallProbe)
  RSpec.configure do |config|
    config.before(:suite) { LogStallProbe.watch }
    config.before { |example| LogStallProbe.example = example.location }
  end
end
