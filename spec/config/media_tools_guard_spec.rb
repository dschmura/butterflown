require "rails_helper"

RSpec.describe MediaToolsGuard do
  def bin_with(*tools)
    Dir.mktmpdir("bin").tap { |directory| tools.each { File.write(File.join(directory, it), "#!/bin/sh\n", perm: 0o755) } }
  end

  it "answers nothing while every tool is on the path" do
    expect(described_class.media_tools_verdict(%w[ffmpeg ffprobe], path: bin_with("ffmpeg", "ffprobe"), github_actions: nil)).to be_nil
  end

  it "skips a missing tool locally, naming it" do
    action, message = described_class.media_tools_verdict(%w[ffmpeg exiftool], path: bin_with("ffmpeg"), github_actions: nil)

    expect([ action, message ]).to eq([ :skip, "exiftool must be on the PATH (on GitHub Actions their absence fails)" ])
  end

  it "fails a missing tool on GitHub Actions" do
    expect(described_class.media_tools_verdict(%w[ffmpeg], path: bin_with, github_actions: "true").first).to eq(:fail)
  end

  it "is not fooled by CI alone, which the pre-push hook sets" do
    expect(described_class.media_tools_verdict(%w[ffmpeg], path: bin_with, github_actions: nil).first).to eq(:skip)
  end

  it "raises in an example on GitHub Actions when a tool is missing" do
    allow(ENV).to receive(:fetch).and_call_original
    allow(ENV).to receive(:fetch).with("PATH").and_return(bin_with)
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with("GITHUB_ACTIONS").and_return("true")

    expect { require_media_tools("ffmpeg") }.to raise_error(RuntimeError, /ffmpeg must be on the PATH/)
  end
end
