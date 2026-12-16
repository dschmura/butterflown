require "rails_helper"
require "rake"

RSpec.describe "stored_files rake tasks" do
  before(:all) { RakeTasks.load_once }

  it "stored_files:check_keys stops with the refusal while a stored file's key is missing" do
    allow(StoredFile::Original).to receive(:unreadable_count).and_return(3)

    expect { RakeTasks.invoke("stored_files:check_keys") }
      .to raise_error(SystemExit).and output(/in the test database whose upload or original was sealed with a key this app no longer has: 3\./).to_stderr
  end

  it "stored_files:check_keys says every key is held when none is missing" do
    allow(StoredFile::Original).to receive(:unreadable_count).and_return(0)

    expect { RakeTasks.invoke("stored_files:check_keys") }.to output("Every stored file's key is still held.\n").to_stdout
  end
end
