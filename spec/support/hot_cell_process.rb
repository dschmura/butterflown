# frozen_string_literal: true

# A real Hot Cell spawned as its own process: a cell forked from a process that has run libvips crashes on Linux.
module HotCellProcess
  def spawn_cell(root)
    directory = File.join(root, "active_storage")
    log = File.join(root, "cell.log")
    pid = Process.spawn({ "HOTCELL_DIR" => directory,
                          "HOTCELL_CONFIG" => Rails.root.join("hotcell/config.rb").to_s,
                          "HOTCELL_OPERATIONS" => Rails.root.join("hotcell/operations").to_s },
                        "bundle", "exec", "hotcell", "--development", out: log, err: log, chdir: Rails.root.to_s)
    give_up = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 30
    until File.socket?(File.join(directory, "work.sock")) && File.socket?(File.join(directory, "control.sock"))
      exited = Process.waitpid(pid, Process::WNOHANG)
      timed_out = Process.clock_gettime(Process::CLOCK_MONOTONIC) > give_up
      stop_cell(pid) if timed_out && !exited
      raise "the cell did not boot:\n#{File.read(log)}" if exited || timed_out
      sleep 0.05
    end
    pid
  end

  def stop_cell(pid)
    return unless pid

    Process.kill(:TERM, pid)
    Process.wait(pid)
  rescue Errno::ESRCH, Errno::ECHILD
    nil
  end
end
