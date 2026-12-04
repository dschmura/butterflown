# Words for the admins' screens. Nothing here decides who sees what: each page asks its item's policy.
# See /docs/developer/moderation.
module ModerationHelper
  # Whose an item is about, by name, or "an anonymous" one: the author of an anonymous memory is never named here.
  def moderation_whose(person)
    person ? t("workspaces.moderations.whose.named", name: person.full_name) : t("workspaces.moderations.whose.anonymous")
  end

  MODERATION_LIST = "mt-4 divide-y divide-border border-y border-border".freeze
  STATUS_PILL = "inline-flex items-center rounded-full border border-border px-3 py-1 text-sm text-text-body".freeze

  DANGER_LINK = "-ms-2 inline-flex min-h-input min-w-11 items-center rounded px-2 text-sm font-medium text-danger underline-offset-4 " \
                "hover:underline focus-ring".freeze

  # A link to a step that can't be taken back, leading to its own page that asks first.
  def danger_link_classes = DANGER_LINK

  # The divided list every admin screen lists its items in.
  def moderation_list_classes = MODERATION_LIST

  # One quiet pill for where an item stands, the same on the queue, an item's page and a member's record: words,
  # never colour alone.
  def status_pill(text, **options) = tag.span(text, class: STATUS_PILL, **options)

  # Where a request stands against its 3 days, in words.
  def clock_words(request, now: Time.current)
    days = ((request.due_at - now) / 1.day).abs.ceil
    return t("workspaces.moderations.show.clock.overdue", count: [ days, 1 ].max) if request.due_at <= now
    return t("workspaces.moderations.show.clock.today") if request.due_at - now < 1.day

    t("workspaces.moderations.show.clock.due", count: days)
  end

  # Where an item stands, in the pill's words: open, or its answer.
  def item_state(item)
    return t("workspaces.moderation.status.open") if item.open?

    item.respond_to?(:outcome) && item.outcome ? t("workspaces.moderation.status.answered", outcome: t("workspaces.audit_logs.show.outcomes.#{item.outcome}")) :
      t("workspaces.moderation.status.closed")
  end

  # The reveal the reader made through this item, if any: the name it gave is for them alone.
  def my_reveal_through(item)
    AuthorReveal.where(workspace: Current.workspace, moderation_item: item, revealed_by: Current.user)
      .includes(:revealed_author).max_by(&:created_at)
  end

  # The other admins' reveals through this item: who, when and why, never whose memory it was.
  def others_reveals_through(item)
    AuthorReveal.where(workspace: Current.workspace, moderation_item: item).where.not(revealed_by: Current.user)
      .includes(:revealed_by).order(:created_at)
  end

  PresetChoice = Data.define(:id, :name, :hint)

  # The presets an admin may move a member to, each with what it lets them do.
  def preset_choices
    Membership::Preset::PRESETS.map do |preset|
      PresetChoice.new(id: preset, name: t("workspaces.members.records.show.presets.#{preset}.name"),
        hint: t("workspaces.members.records.show.presets.#{preset}.hint"))
    end
  end


  # One audit log row as a sentence: who did what, to whom. Reasons and notes stay on the items, except a removal
  # for cause's, which the admins keep here.
  def audit_sentence(row)
    who = row.actor_name.presence || t("workspaces.audit_logs.show.someone")
    key, details = audit_key_and_details(row)
    t("workspaces.audit_logs.show.actions.#{key}", who: who, **details)
  end

  private

  def audit_key_and_details(row)
    metadata = row.metadata.to_h
    return [ "settled_by_deletion", {} ] if metadata["settled_by"]

    case row.action
    when "removal_request.decided" then [ metadata["answered_by"] ? "request_answered_by_author" : "request_decided", outcome(metadata) ]
    when "removal_request.escalated" then [ row.actor_name.present? ? "removal_request_escalated" : "request_escalated_by_clock", {} ]
    when "flag.resolved" then [ "flag_resolved", outcome(metadata) ]
    when "membership.updated" then membership_change(row)
    when "membership.removed_for_cause", "membership.memories_cleared" then [ row.action.tr(".", "_"), { name: member_name(row) } ]
    when "workspace.updated" then [ row.metadata.dig("changes", "archived_at")&.last ? "archived" : "restored", {} ]
    else [ row.action.tr(".", "_"), {} ]
    end
  end

  def outcome(metadata) = { outcome: t("workspaces.audit_logs.show.outcomes.#{metadata.fetch('outcome', 'kept')}") }

  def member_name(row) = row.trackable&.user&.full_name || t("activity.unknown_member")

  def membership_change(row)
    changes = row.metadata.to_h.fetch("changes", {})
    name = member_name(row)
    if changes.key?("role")
      from, to = changes["role"]
      [ "role_changed", { name: name, from: role_name(from), to: role_name(to) } ]
    elsif changes.key?("preset")
      [ "preset_changed", { name: name, preset: t("workspaces.members.records.show.presets.#{changes['preset'].last}.name") } ]
    else
      [ row.display_action == "membership.reactivated" ? "reactivated" : "removed", { name: name } ]
    end
  end

  # A role by the name the community knows it by, read once for the page; a role since deleted by its slug.
  def role_name(slug)
    return t("workspaces.audit_logs.show.no_role") if slug.nil?

    @role_names ||= Role.where(workspace_id: [ nil, Current.workspace&.id ]).pluck(:slug, :name).to_h
    @role_names.fetch(slug, slug.to_s.humanize)
  end
end
