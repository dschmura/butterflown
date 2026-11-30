module RemovalRequestsHelper
  # Where a request stands, in a sentence for the person who made it; the deadline in words, never a countdown.
  def removal_request_status(request)
    date = l(request.due_at.to_date, format: :long)
    key = if request.open?
      request.to_author? ? "waiting_for_author" : "with_admins"
    elsif request.outcome_kept?
      request.to_author? ? "kept_by_author" : "kept_by_admins"
    else
      request.outcome
    end
    t("removal_requests.status.#{key}", date: date)
  end

  # A part named by what it is, never by more than the person already saw.
  def removal_request_part_label(part)
    if part.kind_photo?
      t("workspaces.removal_requests.form.part_photo", alt: part.alt_text)
    else
      t("workspaces.removal_requests.form.part_words", words: truncate(part.body, length: 80, separator: " "))
    end
  end
end
