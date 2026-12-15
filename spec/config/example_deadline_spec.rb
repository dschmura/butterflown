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

  it "is not caught by code under test that rescues StandardError" do
    caught = false

    expect do
      within_example_deadline(0.2) do
        sleep 30
      rescue StandardError
        caught = true
      end
    end.to raise_error(ExampleDeadline::Exceeded)
    expect(caught).to be(false)
  end

  it "is reported as one failed example, and the run carries on" do
    Dir.mktmpdir do |directory|
      path = File.join(directory, "hung_spec.rb")
      File.write(path, <<~SPEC)
        require #{Rails.root.join("spec/support/example_deadline").to_s.inspect}
        RSpec.describe "a hang" do
          it("hangs") { within_example_deadline(0.2) { begin; sleep 30; rescue StandardError; end } }
          it("passes") { expect(1).to eq(1) }
        end
      SPEC
      output, = Open3.capture2e("bundle", "exec", "rspec", "--no-color", "--order", "defined", path, chdir: Rails.root.to_s)

      expect(output).to include("2 examples, 1 failure")
      expect(output).to include("ExampleDeadline::Exceeded")
    end
  end
end
