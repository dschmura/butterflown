module RemovalRequestsHelper
  # Where a request stands, in a sentence for the person who made it; the deadline in words, never a countdown.
  def removal_request_status(request)
    date = l(viewer_day(request.due_at), format: :long)
    key = if request.open?
      request.to_author? ? "waiting_for_author" : "with_admins"
    elsif request.outcome_kept?
      request.to_author? ? "kept_by_author" : "kept_by_admins"
    else
      request.outcome
    end
    t("removal_requests.status.#{key}", date: date)
  end

  # "Removal requested" on a resource: a link to the request when the viewer may read it, else a plain line.
  def removal_requested_notice(resource, requests)
    shown = requests.select { |request| request.shown_to?(Current.user) }
    return if shown.empty?

    request = shown.find { |found| policy(found).show? }
    return tag.p(t("workspaces.memories.removal_requested_admins"), class: "mt-4 text-base text-text-body") unless request

    tag.p(class: "mt-4") do
      link_to t("workspaces.memories.removal_requested"), workspace_removal_request_path(request.workspace, request),
        class: "inline-flex min-h-input min-w-11 items-center rounded text-base font-medium text-interactive hover:text-interactive-hover focus-ring"
    end
  end

  # A part named by what it is, never by more than the person already saw.
  def removal_request_part_label(part)
    if part.kind_photo?
      t("workspaces.removal_requests.form.part_photo", alt: photo_name(part))
    elsif part.kind_file?
      file_name(part)
    else
      t("workspaces.removal_requests.form.part_words", words: part.body.to_s.truncate(80, separator: " "))
    end
  end
end
