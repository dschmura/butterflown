require "rails_helper"
require "rake"

RSpec.describe "Photo originals rake tasks" do
  before(:all) { RakeTasks.load_once }

  def run_task
    Rake::Task["photo_originals:check_keys"].reenable
    captured = StringIO.new
    original = $stdout
    $stdout = captured
    Rake::Task["photo_originals:check_keys"].invoke
    captured.string
  ensure
    $stdout = original
  end

  it "passes when every original's key is still held" do
    allow(MemoryResource::Photo::Original).to receive(:unreadable_count).and_return(0)

    expect(run_task).to include("Every photo original's key is still held.")
  end

  it "fails, loudly, when some original's key is gone" do
    allow(MemoryResource::Photo::Original).to receive(:unreadable_count).and_return(4)

    expect { run_task }.to raise_error(SystemExit) { |exit| expect(exit.status).to eq(1) }
      .and output(/no longer has: 4\. They cannot be read again\. Restore the old key/).to_stderr
  end
end
