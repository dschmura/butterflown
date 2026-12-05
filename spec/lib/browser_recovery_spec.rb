require "rails_helper"
require "rspec/core/sandbox"

RSpec.describe BrowserRecovery do
  # Each example gets its own event list and a log directory it can't leave behind.
  around do |example|
    @events = []
    @log_dir = Pathname.new(Dir.mktmpdir)
    example.run
  ensure
    FileUtils.remove_entry(@log_dir)
  end

  before { allow(described_class).to receive_messages(events: @events, log_dir: @log_dir) }

  def expectation_failure = RSpec::Expectations::ExpectationNotMetError.new("expected Ana, got Ben")

  def multiple(*errors)
    RSpec::Core::MultipleExceptionError.new(*errors)
  end

  describe ".browser_error?" do
    it "counts Chrome dying, Chrome not starting, and Chrome not opening a tab" do
      expect(described_class.browser_error?(Ferrum::DeadBrowserError.new)).to be(true)
      expect(described_class.browser_error?(Ferrum::ProcessTimeoutError.new(30, ""))).to be(true)
      expect(described_class.browser_error?(Ferrum::TimeoutError.new("Target.createTarget"))).to be(true)
    end

    it "doesn't count an assertion failure, a slow page, or any other error" do
      expect(described_class.browser_error?(expectation_failure)).to be(false)
      expect(described_class.browser_error?(Ferrum::TimeoutError.new("Page.navigate"))).to be(false)
      expect(described_class.browser_error?(Capybara::ElementNotFound.new("no button"))).to be(false)
      expect(described_class.browser_error?(nil)).to be(false)
    end

    it "counts several errors only when every one came from the browser" do
      expect(described_class.browser_error?(multiple(Ferrum::DeadBrowserError.new, Ferrum::DeadBrowserError.new)))
        .to be(true)
      expect(described_class.browser_error?(multiple(expectation_failure, Ferrum::DeadBrowserError.new)))
        .to be(false)
    end
  end

  describe ".run_with_one_retry" do
    # Runs one example in a sandboxed RSpec under the same around hook the suite uses, with `outcomes`
    # giving what each run raises (nil passes).
    def run_example(*outcomes)
      runs = 0
      revivals = 0
      status = nil
      RSpec::Core::Sandbox.sandboxed do |config|
        config.around(:each) { |ex| BrowserRecovery.run_with_one_retry(ex, revive: -> { revivals += 1 }) }
        group = RSpec.describe("inner") do
          it("runs") do
            runs += 1
            outcome = outcomes[runs - 1]
            raise outcome if outcome
          end
        end
        group.run
        status = group.examples.first.execution_result.status
      end
      { runs: runs, revivals: revivals, status: status }
    end

    it "gives an example a second run, on a fresh browser, after the browser died" do
      expect(run_example(Ferrum::DeadBrowserError.new, nil)).to eq(runs: 2, revivals: 1, status: :passed)
      expect(@events).to contain_exactly(include(kind: "retry", outcome: "passed",
                                                error: start_with("Ferrum::DeadBrowserError")))
    end

    it "fails the example when the second run fails too, and never runs it a third time" do
      result = run_example(Ferrum::DeadBrowserError.new, Ferrum::DeadBrowserError.new, nil)

      expect(result).to eq(runs: 2, revivals: 1, status: :failed)
      expect(@events.sole).to include(outcome: "failed again")
    end

    it "runs the retry on a fresh example: new lets and subject, no instance variables left from the first run" do
      seen = []
      status = nil
      RSpec::Core::Sandbox.sandboxed do |config|
        config.around(:each) { |ex| BrowserRecovery.run_with_one_retry(ex, revive: -> { }) }
        group = RSpec.describe("inner") do
          it("retries") do
            token = Object.new
            subject = [ token ]
            @befores = (@befores || 0) + 1

            seen << { token: token, subject: subject.first, leftover: @leftover, befores: @befores }
            @leftover = :from_the_first_run
            raise Ferrum::DeadBrowserError if seen.size == 1
          end
        end
        group.run
        status = group.examples.first.execution_result.status
      end

      expect(status).to eq(:passed)
      first, second = seen
      expect(second[:token]).not_to equal(first[:token])
      expect(second[:subject]).to equal(second[:token])
      expect(second).to include(leftover: nil, befores: 1)
    end

    # The retry reaches into RSpec where it has no public API; if an RSpec upgrade moves these, this fails.
    it "still finds the RSpec internals the retry relies on" do
      example = RSpec.current_example

      expect(example.instance_variable_get(:@example_group_instance)).to equal(self)
      expect(example.instance_variable_defined?(:@exception)).to be(true)
      expect(RSpec::Core::ExampleGroup).to respond_to(:set_ivars, :before_context_ivars)
      expect(RSpec.configuration).to respond_to(:configure_example)
    end

    it "never retries an assertion failure" do
      expect(run_example(expectation_failure, nil)).to eq(runs: 1, revivals: 0, status: :failed)
      expect(@events).to be_empty
    end

    it "never retries any other error" do
      expect(run_example(Capybara::ElementNotFound.new("no button"), nil)).to eq(runs: 1, revivals: 0, status: :failed)
    end

    it "writes each retry to the worker's log, so a retry is never silent" do
      run_example(Ferrum::DeadBrowserError.new, nil)

      logged = @log_dir.glob("worker-*.log").flat_map { |file| file.readlines.map { |line| JSON.parse(line) } }
      expect(logged).to contain_exactly(include("kind" => "retry", "outcome" => "passed"))
      expect(described_class.summary).to include("retry", "Ferrum::DeadBrowserError", "passed")
    end
  end

  describe ".summary" do
    it "leaves out the proof spec's deliberate deaths, so the block only appears for real ones" do
      @events << { kind: "retry", spec: "./spec/system/a_spec.rb:3", error: "Ferrum::DeadBrowserError: dead",
                  outcome: "passed", note: "deliberate" }
      expect(described_class.summary).to be_nil

      @events << { kind: "restart", spec: "./spec/system/b_spec.rb:9", error: "Ferrum::DeadBrowserError: dead" }
      expect(described_class.summary).to eq("Browser recovery (1):\n  restart | ./spec/system/b_spec.rb:9 | " \
                                            "Ferrum::DeadBrowserError: dead")
    end
  end

  describe ".start_run" do
    it "empties this worker's log, so a run's log holds only that run" do
      described_class.note_event(:restart, "./spec/system/a_spec.rb:3", Ferrum::DeadBrowserError.new)
      expect(@log_dir.glob("worker-*.log").sum { |file| file.readlines.size }).to eq(1)

      described_class.start_run

      expect(@log_dir.glob("worker-*.log")).to be_empty
    end
  end

  describe "Chrome's start-up" do
    # Stands in for Ferrum::Browser: its private #start fails the first `failures` times.
    def browser_failing_to_start(failures)
      Class.new do
        attr_reader :starts

        define_method(:initialize) do
          @starts = 0
          start
        end

        private

        define_method(:start) do
          @starts += 1
          raise Ferrum::ProcessTimeoutError.new(30, "") if @starts <= failures
        end
      end.prepend(BrowserRecovery::StartWithBackoff)
    end

    it "tries again, waiting a little longer each time, when Chrome is slow to start" do
      pauses = []
      allow(described_class).to receive(:sleeper).and_return(->(seconds) { pauses << seconds })

      browser = browser_failing_to_start(2).new

      expect(browser.starts).to eq(3)
      expect(pauses).to eq([ 1, 2 ])
      expect(@events.map { |event| event[:kind] }).to eq(%w[start_retry start_retry])
    end

    it "gives up after #{BrowserRecovery::START_ATTEMPTS} tries" do
      pauses = []
      allow(described_class).to receive(:sleeper).and_return(->(seconds) { pauses << seconds })

      expect { browser_failing_to_start(BrowserRecovery::START_ATTEMPTS).new }
        .to raise_error(Ferrum::ProcessTimeoutError)
    end
  end
end
