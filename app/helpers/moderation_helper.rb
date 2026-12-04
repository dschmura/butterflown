# Words for the admins' screens. Nothing here decides who sees what: each page asks its item's policy.
# See /docs/developer/moderation.
module ModerationHelper
  # Whose an item is about, by name, or "an anonymous" one: the author of an anonymous memory is never named here.
  def moderation_whose(person)
    person ? t("workspaces.moderations.whose.named", name: person.full_name) : t("workspaces.moderations.whose.anonymous")
  end

  # The reveal the reader made through this item, if any: the name it gave is for them alone.
  def my_reveal_through(item)
    AuthorReveal.where(workspace: Current.workspace, moderation_item: item, revealed_by: Current.user)
      .includes(:revealed_author).max_by(&:created_at)
  end

  PresetChoice = Data.define(:id, :name, :hint)

  # The presets an admin may move a member to, each with what it lets them do.
  def preset_choices
    Membership::Preset::PRESETS.map do |preset|
      PresetChoice.new(id: preset, name: t("workspaces.members.records.show.presets.#{preset}.name"),
        hint: t("workspaces.members.records.show.presets.#{preset}.hint"))
    end
  end

  # Where a flag on someone's record stands: still open, or its answer.
  def history_state(flag)
    flag.open? ? t("workspaces.members.records.show.open") : t("workspaces.audit_logs.show.outcomes.#{flag.outcome}")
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
