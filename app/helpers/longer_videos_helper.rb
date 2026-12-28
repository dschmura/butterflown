# See /docs/developer/longer-videos.
module LongerVideosHelper
  # Rounded up, so a video just over a limit never reads as the limit.
  def video_minutes(seconds) = t("longer_videos.minutes", count: seconds.fdiv(60).ceil)

  def longer_video_status(request)
    return ui(:badge, t("operations.longer_video_requests.index.status.waiting"), variant: :soft, tone: :info) if request.waiting?
    return ui(:badge, t("operations.longer_video_requests.index.status.declined"), variant: :soft, tone: :neutral) if request.declined_at?
    return ui(:badge, t("operations.longer_video_requests.index.status.lapsed"), variant: :soft, tone: :neutral) if request.lapses_at.past? && request.stored_file_id.nil?

    ui(:badge, t("operations.longer_video_requests.index.status.approved"), variant: :soft, tone: :success)
  end

  # What a member's editor takes just now: the usual limits, or the longer ones while a yes is waiting to be used.
  def video_limits_for(user, workspace)
    usual = { size: workspace.file_limit(:video, :size), seconds: workspace.file_limit(:video, :seconds) }
    return usual unless usual[:size] && longer_video_ready?(user, workspace)

    { size: [ usual[:size], LongerVideos.bytes ].max, seconds: [ usual[:seconds], LongerVideos.seconds ].max }
  end

  # Asked once a page, however many editors are on it.
  def longer_video_ready?(user, workspace)
    @longer_video_ready ||= {}
    @longer_video_ready.fetch([ user, workspace ]) { |key| @longer_video_ready[key] = LongerVideoRequest.usable_by(user, workspace).present? }
  end
end
