# What a user agent says about the browser and system someone signed in from.
# Coarse on purpose: enough to recognise your own device, not forensic parsing.
class SignInDevice
  Platform = Data.define(:pattern, :name, :digest_name)

  BROWSERS = {
    "Edge" => /Edg/,
    "Chrome" => /Chrome|CriOS/,
    "Firefox" => /Firefox|FxiOS/,
    "Safari" => /Safari/
  }.freeze

  # Changing a digest_name, a pattern or the order re-alerts everyone on that platform;
  # pinned by spec/requests/known_device_os_labels_spec.rb.
  PLATFORMS = [
    Platform.new(pattern: /iPhone|iPad|iPod/, name: "iOS", digest_name: "iOS"),
    Platform.new(pattern: /Android/, name: "Android", digest_name: "Android"),
    Platform.new(pattern: /Windows/, name: "Windows", digest_name: "Windows"),
    Platform.new(pattern: /Macintosh|Mac OS X/, name: "macOS", digest_name: "Macintosh"),
    Platform.new(pattern: /Linux/, name: "Linux", digest_name: "Linux")
  ].freeze

  def initialize(user_agent)
    @user_agent = user_agent.to_s
  end

  def browser = BROWSERS.find { |_name, pattern| pattern === @user_agent }&.first

  def os = platform&.name

  def digest_os = platform&.digest_name || "Other"

  def label = [ browser, os ].compact.join(" on ").presence || "Unknown device"

  private

  def platform = PLATFORMS.find { |platform| platform.pattern === @user_agent }
end
