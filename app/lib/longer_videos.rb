# How long and how large a video may be once the site admins allow it, from config/longer_videos.yml.
# See /docs/developer/longer-videos.
module LongerVideos
  module_function

  def config = @config ||= Rails.application.config_for(:longer_videos)

  def enabled? = config[:enabled] == true

  def seconds = config[:minutes] * 60

  def bytes = config[:megabytes].megabytes

  def good_for = config[:good_for_days].days

  def limit(key) = { size: bytes, seconds: seconds }[key]
end
