require "rails_helper"
require "open3"
require "tmpdir"

RSpec.describe "bin/branch-changes" do
  def commit_file(repo, name)
    repo.join(name).write("x\n")
    scratch_git(repo, "add", name)
    scratch_git(repo, "commit", "-qm", name)
  end

  def changes(repo)
    script = Rails.root.join("bin/branch-changes").to_s
    out, status = Open3.capture2(CleanGitEnv::HASH, script, chdir: repo.to_s)
    raise "exit #{status.exitstatus}" unless status.success?

    out.lines(chomp: true)
  end

  def with_repo_holding_old_file
    Dir.mktmpdir do |dir|
      repo = Pathname.new(dir)
      scratch_git(repo, "init", "-q", "-b", "work")
      commit_file(repo, "old.txt")
      yield repo
    end
  end

  it "compares with origin/main when it exists, as on a fork with both branches" do
    with_repo_holding_old_file do |repo|
      scratch_git(repo, "update-ref", "refs/remotes/origin/main", "HEAD")
      scratch_git(repo, "update-ref", "refs/remotes/origin/next", "HEAD")
      commit_file(repo, "on_next.txt")
      scratch_git(repo, "update-ref", "refs/remotes/origin/next", "HEAD")
      commit_file(repo, "new.txt")

      expect(changes(repo)).to contain_exactly("on_next.txt", "new.txt")
    end
  end

  it "compares with origin/next on a Fork-button fork, which has no main yet" do
    with_repo_holding_old_file do |repo|
      scratch_git(repo, "update-ref", "refs/remotes/origin/next", "HEAD")
      commit_file(repo, "new.txt")

      expect(changes(repo)).to eq([ "new.txt" ])
    end
  end

  it "lists every tracked file on a first push to an empty repository" do
    with_repo_holding_old_file do |repo|
      commit_file(repo, "new.txt")

      expect(changes(repo)).to contain_exactly("old.txt", "new.txt")
    end
  end

  def head_sha(repo)
    Open3.capture2(CleanGitEnv::HASH, "git", "-C", repo.to_s, "rev-parse", "HEAD").first.strip
  end

  def write_fork_file(repo, sha)
    repo.join(".fork.yml").write("# Fork provenance\n\nname: my_app\ntemplate_baseline: #{sha}\nforked_at: '2026-12-21'\n")
  end

  it "lists only what changed since the template baseline on a fork's first push" do
    with_repo_holding_old_file do |repo|
      write_fork_file(repo, head_sha(repo))
      commit_file(repo, "new.txt")

      expect(changes(repo)).to eq([ "new.txt" ])
    end
  end

  it "reads a quoted template baseline" do
    with_repo_holding_old_file do |repo|
      write_fork_file(repo, "'#{head_sha(repo)}'")
      commit_file(repo, "new.txt")

      expect(changes(repo)).to eq([ "new.txt" ])
    end
  end

  it "lists every tracked file when the baseline commit is not in the history" do
    with_repo_holding_old_file do |repo|
      write_fork_file(repo, "0" * 40)
      commit_file(repo, "new.txt")

      expect(changes(repo)).to contain_exactly("old.txt", "new.txt")
    end
  end

  it "lists every tracked file when the baseline shares no history with HEAD" do
    with_repo_holding_old_file do |repo|
      scratch_git(repo, "checkout", "-q", "--orphan", "other")
      commit_file(repo, "other.txt")
      scratch_git(repo, "checkout", "-q", "work")
      write_fork_file(repo, Open3.capture2(CleanGitEnv::HASH, "git", "-C", repo.to_s, "rev-parse", "other").first.strip)
      scratch_git(repo, "update-ref", "-d", "refs/heads/other")

      expect(changes(repo)).to eq([ "old.txt" ])
    end
  end

  it "prefers origin/next over the baseline" do
    with_repo_holding_old_file do |repo|
      write_fork_file(repo, head_sha(repo))
      commit_file(repo, "on_next.txt")
      scratch_git(repo, "update-ref", "refs/remotes/origin/next", "HEAD")
      commit_file(repo, "new.txt")

      expect(changes(repo)).to eq([ "new.txt" ])
    end
  end
end
