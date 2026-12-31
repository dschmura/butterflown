require "rails_helper"

RSpec.describe "config/initializers/stored_file_storage.rb" do
  def load_with(**settings)
    settings = Rails.application.config_for(:stored_files).merge(settings)
    allow(Rails.application).to receive(:config_for).with(:stored_files).and_return(settings)
    load Rails.root.join("config/initializers/stored_file_storage.rb")
  end

  it "ships a limit of 10 GB for each workspace" do
    expect(StoredFiles.config.workspace_storage).to eq(10.gigabytes)
  end

  [ "10GB", "", 0, -1, 1.5 ].each do |value|
    it "refuses a workspace limit of #{value.inspect}" do
      expect { load_with(workspace_storage: value) }.to raise_error(ArgumentError, /workspace_storage/)
    end
  end

  [ 1, 10.gigabytes, nil ].each do |value|
    it "accepts a workspace limit of #{value.inspect}" do
      expect { load_with(workspace_storage: value) }.not_to raise_error
    end
  end

  it "ships no limit for the whole app" do
    expect(StoredFiles.config.app_storage).to be_nil
  end

  it "refuses a limit for the whole app written as text, and accepts one in bytes" do
    expect { load_with(app_storage: "50GB") }.to raise_error(ArgumentError, /app_storage/)
    expect { load_with(app_storage: 50.gigabytes) }.not_to raise_error
  end
end
