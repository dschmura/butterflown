require "rails_helper"

# `load` defines the class without running it (bottom-of-file guard), matching
# spec/bin/fork_spec.rb's pattern of exercising bin scripts directly.
load Rails.root.join("bin/parallel-rspec")

RSpec.describe ParallelRspecRunner do
  # The runner's progress banners are silenced so they don't read as a real build/parity result.
  def with_runner
    Dir.mktmpdir do |dir|
      workdir = Pathname.new(dir)
      runner = described_class.new(counts_dir: workdir.join("counts"), dry_run_json: workdir.join("dry_run.json"),
                                   stylesheet: workdir.join("tailwind.css"))
      allow(runner).to receive(:puts)
      yield runner, workdir
    end
  end

  def write_counts(workdir, counts_by_worker)
    counts_dir = workdir.join("counts")
    FileUtils.mkdir_p(counts_dir)
    counts_by_worker.each { |worker, count| counts_dir.join("#{worker}.count").write(count.to_s) }
  end

  def write_dry_run(workdir, example_count)
    dry_run_json = workdir.join("dry_run.json")
    FileUtils.mkdir_p(dry_run_json.dirname)
    dry_run_json.write({ summary: { example_count: example_count } }.to_json)
  end

  def with_github_actions(value)
    original = ENV["GITHUB_ACTIONS"]
    ENV["GITHUB_ACTIONS"] = value
    yield
  ensure
    ENV["GITHUB_ACTIONS"] = original
  end

  describe ".shard_files (#495 CI sharding)" do
    def spec_files
      %w[spec/a_spec.rb spec/b_spec.rb spec/c_spec.rb spec/d_spec.rb]
    end

    it "partitions files into disjoint shards whose union is the input" do
      files = spec_files

      shards = (0..1).map { |i| described_class.shard_files(files, runtimes: {}, count: 2, index: i) }

      expect(shards.flatten.sort).to eq(files.sort)
      expect(shards[0] & shards[1]).to be_empty
    end

    it "balances by recorded runtime, not file count" do
      runtimes = { "spec/a_spec.rb" => 100.0, "spec/b_spec.rb" => 5.0,
                   "spec/c_spec.rb" => 5.0, "spec/d_spec.rb" => 5.0 }
      shard_with_a = (0..1).map { |i| described_class.shard_files(spec_files, runtimes: runtimes, count: 2, index: i) }
                           .find { |s| s.include?("spec/a_spec.rb") }

      expect(shard_with_a).to eq(%w[spec/a_spec.rb]),
        "the 100s file should sit alone while the three 5s files share the other shard"
    end

    it "is deterministic across calls (same input, same shards)" do
      first  = described_class.shard_files(spec_files, runtimes: {}, count: 2, index: 0)
      second = described_class.shard_files(spec_files, runtimes: {}, count: 2, index: 0)

      expect(first).to eq(second)
    end

    it "falls back to file size when a file has no recorded runtime" do
      expect {
        described_class.shard_files(spec_files, runtimes: {}, count: 2, index: 0)
      }.not_to raise_error
    end
  end

  describe "#expected_count" do
    it "reads the example count from the dry-run JSON" do
      with_runner do |runner, workdir|
        write_dry_run(workdir, 3502)

        expect(runner.expected_count).to eq(3502)
      end
    end
  end

  describe "#executed_count" do
    it "sums every worker's count file" do
      with_runner do |runner, workdir|
        write_counts(workdir, "1" => 900, "2" => 880, "3" => 872, "4" => 850)

        expect(runner.executed_count).to eq(3502)
      end
    end
  end

  describe "#build_assets!" do
    it "passes silently when the Tailwind build succeeds" do
      with_runner do |runner, _workdir|
        allow(runner).to receive(:system).and_return(true)

        expect { runner.build_assets! }.not_to raise_error
      end
    end

    it "aborts rather than running a suite that would fail on missing CSS" do
      with_runner do |runner, _workdir|
        allow(runner).to receive(:system).and_return(false)

        expect { runner.build_assets! }.to raise_error(SystemExit) do |error|
          expect(error.status).not_to eq(0)
        end
      end
    end

    it "uses the stylesheet the GitHub Actions job has already compiled" do
      with_runner do |runner, workdir|
        workdir.join("tailwind.css").write("body{}")
        allow(runner).to receive(:system).and_return(true)

        with_github_actions("true") { runner.build_assets! }

        expect(runner).not_to have_received(:system)
      end
    end

    it "builds on GitHub Actions when the stylesheet is missing or empty" do
      with_runner do |runner, workdir|
        allow(runner).to receive(:system).and_return(true)

        with_github_actions("true") do
          runner.build_assets!
          workdir.join("tailwind.css").write("")
          runner.build_assets!
        end

        expect(runner).to have_received(:system).with("bundle", "exec", "rails", "tailwindcss:build").twice
      end
    end

    it "rebuilds an existing stylesheet everywhere else, since it may be stale" do
      with_runner do |runner, workdir|
        workdir.join("tailwind.css").write("body{}")
        allow(runner).to receive(:system).and_return(true)

        with_github_actions(nil) { runner.build_assets! }

        expect(runner).to have_received(:system).with("bundle", "exec", "rails", "tailwindcss:build")
      end
    end
  end

  # Ordering is the invariant: lefthook.yml also builds assets before the workers fork (partial CSS, phantom axe).
  it "prepares the worker databases and builds assets before running the suite" do
    with_runner do |runner, _workdir|
      called = []
      allow(runner).to receive(:reset_artifacts)
      allow(runner).to receive(:enumerate!)
      allow(runner).to receive(:expected_count).and_return(0)
      allow(runner).to receive(:verify_count!)
      allow(runner).to receive(:enforce_coverage!)
      allow(runner).to receive(:prepare_databases!) { called << :prepare }
      allow(runner).to receive(:build_assets!) { called << :build }
      allow(runner).to receive(:run_suite!) { called << :suite }

      runner.run

      expect(called).to eq([ :prepare, :build, :suite ])
    end
  end

  describe "#prepare_databases!" do
    it "reloads the schema and seeds into every worker database in one pass" do
      with_runner do |runner, _workdir|
        allow(runner).to receive(:system).and_return(true)

        runner.prepare_databases!

        expect(runner).to have_received(:system).with("bundle", "exec", "rake", "parallel:setup")
      end
    end

    it "aborts rather than running the suite against databases it could not seed" do
      with_runner do |runner, _workdir|
        allow(runner).to receive(:system).and_return(false)

        expect { runner.prepare_databases! }.to raise_error(SystemExit) do |error|
          expect(error.status).not_to eq(0)
        end
      end
    end
  end

  describe "#run_suite! under an explicit SEED (#867)" do
    # A replay must be deterministic from the working tree alone: the normal
    # run groups workers by the LIVE runtime log, which changes between runs.
    it "pins worker grouping to file size so the replay's mapping cannot drift" do
      with_runner do |runner, _workdir|
        captured = nil
        allow(runner).to receive(:system) { |*args| captured = args; true }
        original = ENV["SEED"]
        ENV["SEED"] = "12345"
        allow(runner).to receive(:workers).and_return([ 6, [ "-n", "6" ], "18 cores, load 12.0" ])

        begin
          runner.send(:run_suite!)
        ensure
          original.nil? ? ENV.delete("SEED") : ENV["SEED"] = original
        end

        expect(captured.each_cons(2)).to include([ "--group-by", "filesize" ], [ "-n", "6" ])
        # The worker count is part of the replay, so the replay line names it.
        expect(runner).to have_received(:puts).with(/replay with SEED=12345 PARALLEL_TEST_PROCESSORS=6 /)
      end
    end

    it "leaves normal runs on runtime-balanced grouping" do
      with_runner do |runner, _workdir|
        captured = nil
        allow(runner).to receive(:system) { |*args| captured = args; true }
        original = ENV["SEED"]
        ENV.delete("SEED")

        begin
          runner.send(:run_suite!)
        ensure
          ENV["SEED"] = original unless original.nil?
        end

        expect(captured).not_to include("--group-by")
      end
    end
  end

  describe ".worker_count (fewer workers on a busy machine)" do
    it "takes away what the machine is already busy with" do
      expect(described_class.worker_count(cores: 18, load: 9.4, override: nil)).to eq(9)
      expect(described_class.worker_count(cores: 18, load: 0.5, override: nil)).to eq(18)
    end

    it "never drops under a quarter of the cores" do
      expect(described_class.worker_count(cores: 18, load: 20.0, override: nil)).to eq(4)
      expect(described_class.worker_count(cores: 2, load: 5.0, override: nil)).to eq(1)
    end

    it "uses every core when the load can't be read" do
      expect(described_class.worker_count(cores: 18, load: nil, override: nil)).to eq(18)
    end

    it "leaves the count to parallel_tests when PARALLEL_TEST_PROCESSORS is set, as CI does" do
      expect(described_class.worker_count(cores: 18, load: 20.0, override: "4")).to be_nil
    end
  end

  describe "#workers" do
    def workers_with(runner, processors:, load:)
      allow(described_class).to receive(:load_average).and_return(load)
      allow(Etc).to receive(:nprocessors).and_return(18)
      original = ENV["PARALLEL_TEST_PROCESSORS"]
      processors.nil? ? ENV.delete("PARALLEL_TEST_PROCESSORS") : ENV["PARALLEL_TEST_PROCESSORS"] = processors
      runner.workers
    ensure
      original.nil? ? ENV.delete("PARALLEL_TEST_PROCESSORS") : ENV["PARALLEL_TEST_PROCESSORS"] = original
    end

    it "passes the reduced count to parallel_tests, with the reason" do
      with_runner do |runner, _workdir|
        expect(workers_with(runner, processors: nil, load: 12.0)).to eq([ 6, [ "-n", "6" ], "18 cores, load 12.0" ])
      end
    end

    it "passes no count when PARALLEL_TEST_PROCESSORS is set, and reports that count" do
      with_runner do |runner, _workdir|
        expect(workers_with(runner, processors: "4", load: 12.0)).to eq([ 4, [], "PARALLEL_TEST_PROCESSORS" ])
      end
    end
  end

  describe "#report_browser_recovery" do
    it "lists every restart and retry the workers logged" do
      with_runner do |runner, workdir|
        dir = workdir.join("browser_recovery")
        FileUtils.mkdir_p(dir)
        dir.join("worker-2.log").write({ kind: "retry", spec: "./spec/system/a_spec.rb:3",
                                         error: "Ferrum::DeadBrowserError: dead", outcome: "passed" }.to_json + "\n")

        runner.report_browser_recovery(dir.to_s)

        expect(runner).to have_received(:puts).with(/==> Browser recovery: 1 event/)
        expect(runner).to have_received(:puts)
          .with("    retry | ./spec/system/a_spec.rb:3 | Ferrum::DeadBrowserError: dead | passed")
      end
    end

    it "leaves out the proof spec's deliberate deaths" do
      with_runner do |runner, workdir|
        dir = workdir.join("browser_recovery")
        FileUtils.mkdir_p(dir)
        dir.join("worker-1.log").write({ kind: "retry", spec: "./spec/system/browser_recovery_spec.rb:10",
                                         error: "Ferrum::DeadBrowserError: dead", note: "deliberate" }.to_json + "\n")

        runner.report_browser_recovery(dir.to_s)

        expect(runner).not_to have_received(:puts)
      end
    end

    it "says nothing when nothing needed recovering" do
      with_runner do |runner, workdir|
        runner.report_browser_recovery(workdir.join("none").to_s)

        expect(runner).not_to have_received(:puts)
      end
    end
  end

  describe "#verify_count!" do
    it "passes silently when executed matches expected" do
      with_runner do |runner, workdir|
        write_dry_run(workdir, 10)
        write_counts(workdir, "1" => 4, "2" => 6)

        expect { runner.verify_count! }.not_to raise_error
      end
    end

    # `abort` writes to $stderr directly, so stubbing `puts` does not silence it.
    # Capturing it also lets us assert the diagnostic's content, not just the abort.
    it "aborts with a diagnostic naming the counts and the per-worker split" do
      with_runner do |runner, workdir|
        write_dry_run(workdir, 10)
        write_counts(workdir, "1" => 4, "2" => 5)
        captured = StringIO.new
        original_stderr, $stderr = $stderr, captured

        begin
          expect { runner.verify_count! }.to raise_error(SystemExit) do |error|
            expect(error.status).not_to eq(0)
          end
        ensure
          $stderr = original_stderr
        end

        expect(captured.string).to include("expected 10, ran 9")
        expect(captured.string).to include("worker 1: 4, worker 2: 5")
      end
    end
  end
end
