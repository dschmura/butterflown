require "rails_helper"

RSpec.describe SignInDevice do
  def mac_chrome
    "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"
  end

  def ipad_safari
    "Mozilla/5.0 (iPad; CPU OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1"
  end

  def android_firefox
    "Mozilla/5.0 (Android 14; Mobile; rv:127.0) Gecko/127.0 Firefox/127.0"
  end

  def windows_edge
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36 Edg/126.0.0.0"
  end

  def linux_chrome
    "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"
  end

  it "names the browser and the system" do
    device = SignInDevice.new(mac_chrome)

    expect(device.browser).to eq("Chrome")
    expect(device.os).to eq("macOS")
    expect(device.label).to eq("Chrome on macOS")
  end

  it "keeps the digest's word for a Mac apart from the one people read" do
    device = SignInDevice.new(mac_chrome)

    expect(device.digest_os).to eq("Macintosh")
  end

  it "picks the more specific name when a user agent matches several" do
    labels = [ ipad_safari, android_firefox, windows_edge, linux_chrome ].map { |user_agent| SignInDevice.new(user_agent).label }

    expect(labels).to eq([ "Safari on iOS", "Firefox on Android", "Edge on Windows", "Chrome on Linux" ])
  end

  it "names only the browser when the system is unknown" do
    device = SignInDevice.new("Mozilla/5.0 (X11; CrOS x86_64 14541.0.0) Chrome/126.0.0.0 Safari/537.36")

    expect(device.os).to be_nil
    expect(device.label).to eq("Chrome")
  end

  it "calls a user agent it can't read, or none at all, an unknown device" do
    devices = [ "curl/8.4.0", "", nil ].map { |user_agent| SignInDevice.new(user_agent) }

    expect(devices.map(&:label)).to all(eq("Unknown device"))
    expect(devices.map(&:digest_os)).to all(eq("Other"))
  end
end
