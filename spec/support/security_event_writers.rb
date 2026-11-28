# frozen_string_literal: true

# The single reviewed list of files permitted to write ActivityLog rows
# directly, outside Trackable and record_security_event!.
# spec/code_smells/security_events_route_through_writer_spec.rb proves no
# OTHER file writes directly; dynamic_i18n_keys_have_values_spec.rb derives
# the literal actions these four files may write FROM this same list, rather
# than regex-scanning app/ for the `ActivityLog.create!` shape. A new bypass
# writer must be added here first, so it cannot ship invisible to either
# guard.
#
# A module constant, not a `describe`-block local: a bare constant assigned
# inside a top-level `describe` block lands on Object, not the block's own
# namespace, and collides across spec files CI shards into one worker (the
# ALLOWED collision that broke CI).
module SecurityEventWriters
  # path => why this call site writes ActivityLog directly: best-effort, or must-write-or-roll-back.
  # A security-tier write never belongs here; it goes through record_security_event!.
  ALLOWED = {
    "app/models/concerns/trackable.rb" =>
      "the best-effort, workspace-domain write shape itself — the concern this " \
      "whole tier distinction is documented on",
    "app/models/membership/ownership.rb" =>
      "record_ownership_demotion, reached from a callback-skipping CAS " \
      "update_all, so the concern's callbacks cannot fire for it",
    "app/controllers/application_controller.rb" =>
      "log_blocked_role_grant, which records a REFUSAL — there is no persisted " \
      "record to track, so Trackable has nothing to hang off",
    "app/models/invitation/suppression.rb" =>
      "record_suppressed_delivery — best-effort, admin-visibility, fired from " \
      "mailer callbacks where Trackable's hooks must not run (a block oracle " \
      "otherwise)",
    "app/models/moderation/audited.rb" =>
      "audit! for moderation decisions, urgent hides, relays, resolutions and " \
      "reveals — the opposite guarantee: the row is part of the act and a " \
      "failure rolls the act back, so it must not go through create_activity",
    "app/models/membership/departure.rb" =>
      "clear_memories_for_cause!, whose admin-only row must be written or the " \
      "clearing rolls back; create_activity would swallow the failure"
  }.freeze
end
