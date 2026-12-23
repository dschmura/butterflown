# frozen_string_literal: true

module AccountActivityHelper
  # Metadata stays off the card, so user-typed text can't reach it. A new-device sign-in is
  # the exception: a row from before `device` was recorded has only the system's name.
  def account_activity_label(entry)
    device = entry.metadata.to_h.values_at("device", "os").find(&:present?)
    bare = "settings.sessions.activity.#{entry.action}"

    if device && ActivityLog::SECURITY_ACTIONS_WITH_OS.include?(entry.action)
      t("#{bare}_with_os", os: device)
    else
      t(bare)
    end
  end

  # The exact moment behind a row's relative time, for the `title` on its
  # <time>. "About 5 hours ago" is the right default for scanning, but not
  # enough to decide whether an unfamiliar sign-in was yours.
  #
  # `title` is additive to the accessible name rather than a replacement:
  # accname consults `title` only as a last resort, for an element with no
  # text content. This <time> has content, so screen readers keep announcing
  # the relative text and the title is a sighted-hover affordance on top.
  #
  def account_activity_timestamp(entry)
    viewer_local_timestamp(entry.created_at)
  end

  # Any absolute time shown to the signed-in user, in their zone.
  # UserPreferences#time_zone is the single owner of the unset-or-unrecognized
  # fallback rule — never re-derive it here.
  def viewer_local_timestamp(time)
    zone = Current.user.preferences&.time_zone || Time.zone
    l(time.in_time_zone(zone), format: :account_activity)
  end
end
