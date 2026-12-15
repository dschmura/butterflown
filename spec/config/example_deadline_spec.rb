require "rails_helper"

RSpec.describe ExampleDeadline do
  it "fails a stubbed hang once its deadline passes, instead of waiting it out" do
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    expect { within_example_deadline(0.2) { sleep 30 } }.to raise_error(ExampleDeadline::Exceeded, /after 0\.2 seconds/)
    expect(Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).to be < 5
  end

  it "fails when a child process the example waits on hangs" do
    expect { within_example_deadline(0.2) { system("sleep", "30") } }.to raise_error(ExampleDeadline::Exceeded)
  end

  it "leaves an example that finishes in time alone" do
    expect(within_example_deadline(5) { :finished }).to eq(:finished)
  end
end
