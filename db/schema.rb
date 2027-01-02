# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.2].define(version: 2027_01_01_120000) do
  create_table "access_requests", force: :cascade do |t|
    t.string "email_address", null: false
    t.string "note"
    t.datetime "admitted_at"
    t.integer "admitted_by_id"
    t.datetime "declined_at"
    t.datetime "digested_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "declined_by_id"
    t.index ["admitted_by_id"], name: "index_access_requests_on_admitted_by_id"
    t.index ["declined_by_id"], name: "index_access_requests_on_declined_by_id"
    t.index ["digested_at"], name: "index_access_requests_on_digested_at"
    t.index ["email_address"], name: "index_access_requests_on_email_address", unique: true
  end

  create_table "action_text_rich_texts", force: :cascade do |t|
    t.string "name", null: false
    t.text "body"
    t.string "record_type", null: false
    t.bigint "record_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["record_type", "record_id", "name"], name: "index_action_text_rich_texts_uniqueness", unique: true
  end

  create_table "active_storage_attachments", force: :cascade do |t|
    t.string "name", null: false
    t.string "record_type", null: false
    t.bigint "record_id", null: false
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id_for_stored_files", unique: true, where: "record_type = 'StoredFile'"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.string "key", null: false
    t.string "filename", null: false
    t.string "content_type"
    t.text "metadata"
    t.string "service_name", null: false
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.datetime "created_at", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "activity_logs", force: :cascade do |t|
    t.integer "actor_id"
    t.string "action", null: false
    t.string "trackable_type", null: false
    t.integer "trackable_id", null: false
    t.integer "workspace_id"
    t.string "visibility", default: "workspace", null: false
    t.json "metadata", default: {}
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "actor_name"
    t.index ["actor_id"], name: "index_activity_logs_on_actor_id"
    t.index ["created_at"], name: "index_activity_logs_on_created_at"
    t.index ["trackable_type", "trackable_id", "created_at"], name: "index_activity_logs_on_trackable_and_created_at"
    t.index ["workspace_id", "created_at"], name: "index_activity_logs_on_workspace_id_and_created_at"
    t.check_constraint "visibility IN ('workspace','admin','personal')", name: "activity_logs_visibility_valid"
  end

  create_table "authentications", force: :cascade do |t|
    t.integer "user_id", null: false
    t.string "provider"
    t.string "uid"
    t.datetime "verified_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "avatar_url"
    t.string "email"
    t.string "pending_invitation_token"
    t.string "pending_join_link_digest"
    t.index ["pending_invitation_token"], name: "index_authentications_on_pending_invitation_token", where: "pending_invitation_token IS NOT NULL"
    t.index ["provider", "uid"], name: "index_authentications_on_provider_and_uid", unique: true
    t.index ["user_id", "provider"], name: "index_authentications_on_user_id_and_provider", unique: true
    t.index ["user_id"], name: "index_authentications_on_user_id"
  end

  create_table "author_reveals", force: :cascade do |t|
    t.integer "workspace_id", null: false
    t.integer "memory_id"
    t.integer "revealed_by_id", null: false
    t.text "reason", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "moderation_item_type"
    t.integer "moderation_item_id"
    t.integer "revealed_author_id"
    t.boolean "by_operator", default: false, null: false
    t.index ["memory_id"], name: "index_author_reveals_on_memory_id"
    t.index ["moderation_item_type", "moderation_item_id"], name: "index_author_reveals_on_moderation_item"
    t.index ["revealed_author_id"], name: "index_author_reveals_on_revealed_author_id"
    t.index ["revealed_by_id"], name: "index_author_reveals_on_revealed_by_id"
    t.index ["workspace_id"], name: "index_author_reveals_on_workspace_id"
  end

  create_table "block_prompts", force: :cascade do |t|
    t.integer "workspace_id", null: false
    t.integer "user_id", null: false
    t.integer "blocked_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["blocked_id"], name: "index_block_prompts_on_blocked_id"
    t.index ["user_id"], name: "index_block_prompts_on_user_id"
    t.index ["workspace_id", "user_id", "blocked_id"], name: "index_block_prompts_on_workspace_id_and_user_id_and_blocked_id", unique: true
  end

  create_table "block_reports", force: :cascade do |t|
    t.integer "workspace_id", null: false
    t.integer "reporter_id", null: false
    t.integer "reported_id", null: false
    t.string "reason", null: false
    t.text "note"
    t.integer "resolved_by_id"
    t.datetime "resolved_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["reported_id"], name: "index_block_reports_on_reported_id"
    t.index ["reporter_id"], name: "index_block_reports_on_reporter_id"
    t.index ["resolved_by_id"], name: "index_block_reports_on_resolved_by_id"
    t.index ["workspace_id", "reporter_id", "reported_id"], name: "index_block_reports_one_open_per_person", unique: true, where: "resolved_at IS NULL"
    t.index ["workspace_id"], name: "index_block_reports_on_workspace_id"
    t.index ["workspace_id"], name: "index_block_reports_open", where: "resolved_at IS NULL"
    t.check_constraint "reason IN ('harassment','unwanted_contact','something_they_posted','other')", name: "block_reports_reason_valid"
  end

  create_table "blocks", force: :cascade do |t|
    t.integer "workspace_id", null: false
    t.integer "blocker_id", null: false
    t.integer "blocked_id", null: false
    t.boolean "everywhere", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["blocked_id"], name: "index_blocks_on_blocked_id"
    t.index ["blocker_id"], name: "index_blocks_on_blocker_id"
    t.index ["workspace_id", "blocker_id", "blocked_id"], name: "index_blocks_on_workspace_id_and_blocker_id_and_blocked_id", unique: true
    t.check_constraint "blocker_id <> blocked_id", name: "blocks_not_yourself"
  end

  create_table "client_accesses", force: :cascade do |t|
    t.integer "project_id", null: false
    t.integer "user_id", null: false
    t.datetime "discarded_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["discarded_at"], name: "index_client_accesses_on_discarded_at"
    t.index ["project_id", "user_id"], name: "index_client_accesses_on_project_id_and_user_id", unique: true
    t.index ["user_id"], name: "index_client_accesses_on_user_id"
  end

  create_table "code_of_conduct_acceptances", force: :cascade do |t|
    t.integer "user_id", null: false
    t.integer "workspace_id", null: false
    t.string "version", null: false
    t.datetime "created_at", null: false
    t.index ["user_id", "workspace_id", "version"], name: "index_code_of_conduct_acceptances_on_who_where_which"
    t.index ["workspace_id"], name: "index_code_of_conduct_acceptances_on_workspace_id"
  end

  create_table "comments", force: :cascade do |t|
    t.integer "memory_id", null: false
    t.string "commentable_type", null: false
    t.integer "commentable_id", null: false
    t.integer "author_id", null: false
    t.datetime "hidden_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["author_id"], name: "index_comments_on_author_id"
    t.index ["commentable_type", "commentable_id"], name: "index_comments_on_commentable"
    t.index ["memory_id"], name: "index_comments_on_memory_id"
    t.check_constraint "commentable_type IN ('Memory','MemoryResource')", name: "comments_commentable_type_valid"
  end

  create_table "documents", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "embeds", force: :cascade do |t|
    t.integer "workspace_id", null: false
    t.integer "creator_id"
    t.string "holder_type"
    t.integer "holder_id"
    t.string "provider", null: false
    t.string "media_key", null: false
    t.string "state", default: "waiting", null: false
    t.text "title"
    t.datetime "checked_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["creator_id"], name: "index_embeds_on_creator_id"
    t.index ["holder_type", "holder_id"], name: "index_embeds_on_holder"
    t.index ["workspace_id"], name: "index_embeds_on_workspace_id"
  end

  create_table "flags", force: :cascade do |t|
    t.integer "workspace_id", null: false
    t.string "flaggable_type"
    t.integer "flaggable_id"
    t.integer "flagger_id", null: false
    t.text "reason", null: false
    t.string "outcome"
    t.integer "resolved_by_id"
    t.datetime "resolved_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "hid_at"
    t.integer "flagged_author_id"
    t.boolean "anonymous", default: false, null: false
    t.integer "hidden_author_id"
    t.boolean "hidden_directly", default: false, null: false
    t.index ["flaggable_type", "flaggable_id", "flagger_id"], name: "index_flags_one_per_flagger", unique: true
    t.index ["flaggable_type", "flaggable_id"], name: "index_flags_on_flaggable"
    t.index ["flagged_author_id"], name: "index_flags_on_flagged_author_id"
    t.index ["flagger_id"], name: "index_flags_on_flagger_id"
    t.index ["hidden_author_id"], name: "index_flags_on_hidden_author_id"
    t.index ["resolved_by_id"], name: "index_flags_on_resolved_by_id"
    t.index ["workspace_id"], name: "index_flags_on_workspace_id"
    t.index ["workspace_id"], name: "index_flags_open", where: "resolved_at IS NULL"
    t.check_constraint "(outcome IS NULL) = (resolved_at IS NULL)", name: "flags_resolved_with_outcome"
    t.check_constraint "flaggable_type IN ('Memory','MemoryResource','Comment')", name: "flags_flaggable_type_valid"
    t.check_constraint "outcome IS NULL OR outcome IN ('removed','changed','kept')", name: "flags_outcome_valid"
  end

  create_table "invitation_blocks", force: :cascade do |t|
    t.integer "inviter_id", null: false
    t.string "email", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["email", "inviter_id"], name: "index_invitation_blocks_on_email_and_inviter", unique: true
    t.index ["inviter_id"], name: "index_invitation_blocks_on_inviter_id"
  end

  create_table "invitations", force: :cascade do |t|
    t.string "invitable_type", null: false
    t.integer "invitable_id", null: false
    t.string "email"
    t.string "token", null: false
    t.integer "role_id"
    t.integer "invited_by_id", null: false
    t.integer "accepted_by_id"
    t.string "status", default: "pending", null: false
    t.datetime "expires_at", null: false
    t.datetime "accepted_at"
    t.datetime "declined_at"
    t.datetime "revoked_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "project_role"
    t.datetime "suppressed_at"
    t.boolean "client", default: false, null: false
    t.text "invitee_name"
    t.text "note"
    t.index ["accepted_by_id"], name: "index_invitations_on_accepted_by_id"
    t.index ["email", "invitable_type", "invitable_id", "invited_by_id"], name: "index_invitations_pending_ghosts", unique: true, where: "status = 'pending' AND suppressed_at IS NOT NULL"
    t.index ["email", "invitable_type", "invitable_id"], name: "index_invitations_pending_live", unique: true, where: "status = 'pending' AND suppressed_at IS NULL"
    t.index ["invitable_type", "invitable_id"], name: "index_invitations_on_invitable"
    t.index ["invited_by_id"], name: "index_invitations_on_invited_by_id"
    t.index ["role_id"], name: "index_invitations_on_role_id"
    t.index ["token"], name: "index_invitations_on_token", unique: true
  end

  create_table "longer_video_requests", force: :cascade do |t|
    t.integer "workspace_id", null: false
    t.integer "user_id", null: false
    t.integer "decided_by_id"
    t.integer "stored_file_id"
    t.integer "seconds"
    t.bigint "bytes", null: false
    t.text "note"
    t.datetime "approved_at"
    t.datetime "declined_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["decided_by_id"], name: "index_longer_video_requests_on_decided_by_id"
    t.index ["stored_file_id"], name: "index_longer_video_requests_on_stored_file_id"
    t.index ["user_id"], name: "index_longer_video_requests_on_user_id"
    t.index ["workspace_id", "user_id"], name: "index_longer_video_requests_on_one_waiting", unique: true, where: "approved_at IS NULL AND declined_at IS NULL"
    t.index ["workspace_id"], name: "index_longer_video_requests_on_workspace_id"
  end

  create_table "magic_link_tokens", force: :cascade do |t|
    t.string "email", null: false
    t.datetime "expires_at", null: false
    t.datetime "consumed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "intent"
    t.string "token_digest", null: false
    t.datetime "superseded_at"
    t.index ["email"], name: "index_magic_link_tokens_on_email_unconsumed", unique: true, where: "consumed_at IS NULL"
    t.index ["token_digest"], name: "index_magic_link_tokens_on_token_digest", unique: true
  end

  create_table "memberships", force: :cascade do |t|
    t.integer "user_id", null: false
    t.integer "workspace_id", null: false
    t.integer "role_id", null: false
    t.datetime "discarded_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "last_accessed_at"
    t.string "preset", default: "contributor", null: false
    t.string "mention_setting", default: "approve", null: false
    t.string "departure"
    t.boolean "name_removed", default: false, null: false
    t.string "joining_step"
    t.integer "arrived_year"
    t.boolean "arrived_year_approximate", default: false, null: false
    t.integer "left_year"
    t.boolean "left_year_approximate", default: false, null: false
    t.index ["discarded_at"], name: "index_memberships_on_discarded_at"
    t.index ["role_id"], name: "index_memberships_on_role_id"
    t.index ["user_id", "last_accessed_at"], name: "index_memberships_on_user_id_and_last_accessed_at"
    t.index ["user_id", "workspace_id"], name: "index_memberships_on_user_id_and_workspace_id", unique: true
    t.index ["workspace_id"], name: "index_memberships_on_workspace_id"
    t.check_constraint "departure IN ('left','removed','removed_for_cause')", name: "memberships_departure_valid"
    t.check_constraint "departure IS NULL OR discarded_at IS NOT NULL", name: "memberships_departure_only_when_gone"
    t.check_constraint "joining_step IN ('welcome','guidelines','mentions','profile')", name: "memberships_joining_step_valid"
    t.check_constraint "mention_setting IN ('approve','okay')", name: "memberships_mention_setting_valid"
    t.check_constraint "preset IN ('contributor','participant','reader')", name: "memberships_preset_valid"
  end

  create_table "memories", force: :cascade do |t|
    t.integer "workspace_id", null: false
    t.integer "author_id", null: false
    t.boolean "anonymous", default: false, null: false
    t.string "visibility", default: "only_me", null: false
    t.string "comment_rule", default: "viewers", null: false
    t.string "reflect_rule", default: "viewers", null: false
    t.string "tag_rule", default: "viewers", null: false
    t.boolean "visible_to_guests", default: false, null: false
    t.datetime "discarded_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "title"
    t.string "happened"
    t.string "place"
    t.boolean "author_was_there", default: true, null: false
    t.integer "happened_year"
    t.index ["author_id"], name: "index_memories_on_author_id"
    t.index ["discarded_at"], name: "index_memories_on_discarded_at"
    t.index ["workspace_id", "happened_year"], name: "index_memories_on_workspace_id_and_happened_year"
    t.index ["workspace_id", "visibility"], name: "index_memories_on_workspace_id_and_visibility"
    t.index ["workspace_id"], name: "index_memories_on_workspace_id"
    t.check_constraint "comment_rule IN ('viewers','author')", name: "memories_comment_rule_valid"
    t.check_constraint "reflect_rule IN ('viewers','author')", name: "memories_reflect_rule_valid"
    t.check_constraint "tag_rule IN ('viewers','author')", name: "memories_tag_rule_valid"
    t.check_constraint "visibility IN ('only_me','specific_people','community')", name: "memories_visibility_valid"
  end

  create_table "memory_accesses", force: :cascade do |t|
    t.integer "memory_id", null: false
    t.integer "user_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["memory_id", "user_id"], name: "index_memory_accesses_on_memory_id_and_user_id", unique: true
    t.index ["user_id"], name: "index_memory_accesses_on_user_id"
  end

  create_table "memory_links", force: :cascade do |t|
    t.integer "workspace_id", null: false
    t.integer "downstream_id", null: false
    t.integer "upstream_id", null: false
    t.datetime "removed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["downstream_id", "upstream_id"], name: "index_memory_links_on_downstream_id_and_upstream_id", unique: true
    t.index ["downstream_id"], name: "index_memory_links_one_upstream", unique: true, where: "removed_at IS NULL"
    t.index ["upstream_id"], name: "index_memory_links_on_upstream_id"
    t.index ["workspace_id"], name: "index_memory_links_on_workspace_id"
  end

  create_table "memory_resources", force: :cascade do |t|
    t.integer "memory_id", null: false
    t.integer "contributor_id", null: false
    t.string "kind", null: false
    t.text "body"
    t.string "content_warning"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "hidden_at"
    t.text "alt_text"
    t.string "taken_on"
    t.string "place"
    t.boolean "share_details", default: false, null: false
    t.datetime "photo_cleaned_at"
    t.integer "kept_as_memory_id"
    t.string "original_content_type"
    t.string "original_key_fingerprint"
    t.boolean "cover", default: false, null: false
    t.integer "position"
    t.integer "photo_id"
    t.string "framing"
    t.index ["contributor_id"], name: "index_memory_resources_on_contributor_id"
    t.index ["kept_as_memory_id"], name: "index_memory_resources_on_kept_as_memory_id"
    t.index ["memory_id", "photo_id"], name: "index_memory_resources_on_memory_id_and_photo_id", unique: true
    t.index ["memory_id"], name: "index_memory_resources_on_memory_id"
    t.index ["memory_id"], name: "index_memory_resources_on_one_cover", unique: true, where: "cover"
    t.index ["original_key_fingerprint"], name: "index_memory_resources_on_original_key_fingerprint"
    t.index ["photo_id"], name: "index_memory_resources_on_photo_id"
    t.check_constraint "kind IN ('written_reflection','photo','file')", name: "memory_resources_kind_valid"
  end

  create_table "mentions", force: :cascade do |t|
    t.integer "memory_resource_id", null: false
    t.integer "mentioned_user_id"
    t.string "typed_name"
    t.integer "mentioned_by_id", null: false
    t.string "state", null: false
    t.datetime "state_changed_at", null: false
    t.datetime "expires_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["memory_resource_id", "mentioned_user_id"], name: "index_mentions_on_memory_resource_id_and_mentioned_user_id", unique: true, where: "\"mentioned_user_id\" IS NOT NULL"
    t.index ["memory_resource_id"], name: "index_mentions_on_memory_resource_id"
    t.index ["mentioned_by_id"], name: "index_mentions_on_mentioned_by_id"
    t.index ["mentioned_user_id"], name: "index_mentions_on_mentioned_user_id"
    t.index ["state", "expires_at"], name: "index_mentions_on_state_and_expires_at"
    t.check_constraint "(mentioned_user_id IS NULL) <> (typed_name IS NULL)", name: "mentions_person_or_name"
    t.check_constraint "state IN ('pending','approved','unnamed')", name: "mentions_state_valid"
  end

  create_table "noticed_events", force: :cascade do |t|
    t.string "type"
    t.string "record_type"
    t.bigint "record_id"
    t.json "params"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "notifications_count"
    t.string "idempotency_key"
    t.datetime "dispatched_at"
    t.index ["created_at"], name: "index_noticed_events_undispatched", where: "dispatched_at IS NULL"
    t.index ["idempotency_key"], name: "index_noticed_events_on_idempotency_key", unique: true, where: "idempotency_key IS NOT NULL"
    t.index ["record_type", "record_id"], name: "index_noticed_events_on_record"
  end

  create_table "noticed_notifications", force: :cascade do |t|
    t.string "type"
    t.bigint "event_id", null: false
    t.string "recipient_type", null: false
    t.bigint "recipient_id", null: false
    t.datetime "read_at", precision: nil
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["event_id"], name: "index_noticed_notifications_on_event_id"
    t.index ["recipient_type", "recipient_id", "read_at", "created_at"], name: "index_noticed_notifications_on_recipient_read_created"
    t.check_constraint "recipient_type = 'User'", name: "recipient_type_user_only_v1"
  end

  create_table "operator_interventions", force: :cascade do |t|
    t.integer "workspace_id", null: false
    t.integer "operator_id", null: false
    t.integer "appointed_id", null: false
    t.integer "removed_id", null: false
    t.string "appointed_as", null: false
    t.string "removal", null: false
    t.text "reason", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["appointed_id"], name: "index_operator_interventions_on_appointed_id"
    t.index ["operator_id"], name: "index_operator_interventions_on_operator_id"
    t.index ["removed_id"], name: "index_operator_interventions_on_removed_id"
    t.index ["workspace_id"], name: "index_operator_interventions_on_workspace_id"
    t.check_constraint "appointed_as IN ('admin','owner')", name: "operator_interventions_appointed_as_valid"
    t.check_constraint "removal IN ('removed','removed_for_cause')", name: "operator_interventions_removal_valid"
  end

  create_table "operatorships", force: :cascade do |t|
    t.integer "user_id", null: false
    t.integer "granted_by_id"
    t.datetime "discarded_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["discarded_at"], name: "index_operatorships_on_discarded_at"
    t.index ["granted_by_id"], name: "index_operatorships_on_granted_by_id"
    t.index ["user_id"], name: "index_operatorships_on_user_id"
    t.index ["user_id"], name: "index_operatorships_on_user_id_where_kept", unique: true, where: "discarded_at IS NULL"
  end

  create_table "personal_hides", force: :cascade do |t|
    t.integer "user_id", null: false
    t.integer "memory_resource_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "memory_id"
    t.index ["memory_id"], name: "index_personal_hides_on_memory_id"
    t.index ["memory_resource_id"], name: "index_personal_hides_on_memory_resource_id"
    t.index ["user_id", "memory_id"], name: "index_personal_hides_on_user_id_and_memory_id", unique: true, where: "memory_id IS NOT NULL"
    t.index ["user_id", "memory_resource_id"], name: "index_personal_hides_on_user_id_and_memory_resource_id", unique: true
    t.index ["user_id"], name: "index_personal_hides_on_user_id"
    t.check_constraint "(memory_id IS NULL) <> (memory_resource_id IS NULL)", name: "personal_hides_one_target"
  end

  create_table "photos", force: :cascade do |t|
    t.integer "owner_id", null: false
    t.text "description"
    t.string "taken_on"
    t.string "place"
    t.datetime "cleaned_at"
    t.string "original_content_type"
    t.string "original_key_fingerprint"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "framing"
    t.index ["original_key_fingerprint"], name: "index_photos_on_original_key_fingerprint"
    t.index ["owner_id"], name: "index_photos_on_owner_id"
  end

  create_table "project_memberships", force: :cascade do |t|
    t.integer "project_id", null: false
    t.integer "user_id", null: false
    t.string "role", default: "editor", null: false
    t.boolean "pinned", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["project_id", "user_id"], name: "index_project_memberships_on_project_id_and_user_id", unique: true
    t.index ["project_id"], name: "index_project_memberships_on_project_id"
    t.index ["user_id"], name: "index_project_memberships_on_user_id"
  end

  create_table "projects", force: :cascade do |t|
    t.integer "workspace_id", null: false
    t.string "name", null: false
    t.text "description"
    t.string "slug", null: false
    t.integer "created_by_id", null: false
    t.datetime "discarded_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.json "enabled_tools", default: [], null: false
    t.boolean "clientside_enabled", default: false, null: false
    t.datetime "archived_at"
    t.index ["archived_at"], name: "index_projects_on_archived_at"
    t.index ["created_by_id"], name: "index_projects_on_created_by_id"
    t.index ["discarded_at"], name: "index_projects_on_discarded_at"
    t.index ["workspace_id", "slug"], name: "index_projects_on_workspace_id_and_slug", unique: true
  end

  create_table "reauthentication_challenges", force: :cascade do |t|
    t.integer "user_id", null: false
    t.string "code_digest", null: false
    t.datetime "expires_at", null: false
    t.datetime "consumed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id"], name: "index_active_reauth_challenge_per_user", unique: true, where: "consumed_at IS NULL"
    t.index ["user_id"], name: "index_reauthentication_challenges_on_user_id"
  end

  create_table "removal_requests", force: :cascade do |t|
    t.integer "workspace_id", null: false
    t.integer "memory_resource_id"
    t.integer "requester_id", null: false
    t.string "recipients", null: false
    t.text "reason", null: false
    t.datetime "due_at", null: false
    t.datetime "relayed_at"
    t.string "outcome"
    t.integer "decided_by_id"
    t.datetime "decided_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "hid_at"
    t.integer "resource_author_id"
    t.boolean "anonymous", default: false, null: false
    t.datetime "escalated_at"
    t.integer "hidden_author_id"
    t.datetime "author_kept_at"
    t.text "author_note"
    t.index ["decided_by_id"], name: "index_removal_requests_on_decided_by_id"
    t.index ["hidden_author_id"], name: "index_removal_requests_on_hidden_author_id"
    t.index ["memory_resource_id", "requester_id"], name: "index_removal_requests_on_memory_resource_id_and_requester_id", unique: true
    t.index ["memory_resource_id"], name: "index_removal_requests_on_memory_resource_id"
    t.index ["requester_id"], name: "index_removal_requests_on_requester_id"
    t.index ["resource_author_id"], name: "index_removal_requests_on_resource_author_id"
    t.index ["workspace_id", "due_at"], name: "index_removal_requests_open_by_due", where: "decided_at IS NULL"
    t.index ["workspace_id"], name: "index_removal_requests_on_workspace_id"
    t.check_constraint "(outcome IS NULL) = (decided_at IS NULL)", name: "removal_requests_decided_with_outcome"
    t.check_constraint "outcome IS NULL OR outcome IN ('removed','changed','kept')", name: "removal_requests_outcome_valid"
    t.check_constraint "recipients IN ('author','admins')", name: "removal_requests_recipients_valid"
  end

  create_table "resources", force: :cascade do |t|
    t.integer "project_id", null: false
    t.string "resourceable_type", null: false
    t.integer "resourceable_id", null: false
    t.string "title", null: false
    t.string "status", default: "draft", null: false
    t.integer "created_by_id", null: false
    t.integer "position", default: 0, null: false
    t.datetime "discarded_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "shared_with_client", default: false, null: false
    t.index ["created_by_id"], name: "index_resources_on_created_by_id"
    t.index ["discarded_at"], name: "index_resources_on_discarded_at"
    t.index ["project_id", "position"], name: "index_resources_on_project_id_and_position"
    t.index ["resourceable_type", "resourceable_id"], name: "index_resources_on_resourceable_type_and_resourceable_id", unique: true
  end

  create_table "roles", force: :cascade do |t|
    t.string "name", null: false
    t.string "slug", null: false
    t.json "permissions", default: {}
    t.integer "workspace_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["slug"], name: "index_roles_on_slug_where_global", unique: true, where: "workspace_id IS NULL"
    t.index ["workspace_id", "slug"], name: "index_roles_on_workspace_id_and_slug", unique: true
    t.index ["workspace_id"], name: "index_roles_on_workspace_id"
  end

  create_table "sessions", force: :cascade do |t|
    t.integer "user_id", null: false
    t.string "ip_address"
    t.string "user_agent"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "last_active_at"
    t.datetime "reauthenticated_at"
    t.index ["user_id"], name: "index_sessions_on_user_id"
  end

  create_table "stored_files", force: :cascade do |t|
    t.integer "workspace_id"
    t.string "holder_type"
    t.bigint "holder_id"
    t.integer "uploader_id"
    t.string "kind", null: false
    t.string "state", null: false
    t.string "failure"
    t.integer "revision", default: 0, null: false
    t.string "original_content_type"
    t.string "original_key_fingerprint"
    t.text "details"
    t.json "shown_details", default: [], null: false
    t.json "edits", default: {}, null: false
    t.text "description"
    t.integer "width"
    t.integer "height"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "processing_started_at"
    t.integer "copied_from_id"
    t.string "slot"
    t.integer "position"
    t.string "label"
    t.integer "parent_id"
    t.integer "copied_by_id"
    t.datetime "original_removed_at"
    t.boolean "longer_video", default: false, null: false
    t.index ["copied_by_id"], name: "index_stored_files_on_copied_by_id"
    t.index ["copied_from_id"], name: "index_stored_files_on_copied_from_id"
    t.index ["holder_type", "holder_id", "slot"], name: "index_stored_files_on_holder_type_and_holder_id_and_slot"
    t.index ["original_key_fingerprint"], name: "index_stored_files_on_original_key_fingerprint"
    t.index ["parent_id"], name: "index_stored_files_on_parent_id"
    t.index ["state"], name: "index_stored_files_on_state"
    t.index ["uploader_id"], name: "index_stored_files_on_uploader_id"
    t.index ["workspace_id"], name: "index_stored_files_on_workspace_id"
    t.check_constraint "(holder_type IS NULL) = (holder_id IS NULL)", name: "stored_files_holder_whole"
    t.check_constraint "kind IN ('image', 'pdf', 'audio', 'video', 'caption')", name: "stored_files_kind_known"
    t.check_constraint "state IN ('waiting', 'processing', 'ready', 'failed')", name: "stored_files_state_known"
  end

  create_table "taggings", force: :cascade do |t|
    t.integer "tag_id", null: false
    t.string "taggable_type", null: false
    t.integer "taggable_id", null: false
    t.integer "added_by_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["added_by_id"], name: "index_taggings_on_added_by_id"
    t.index ["tag_id", "taggable_type", "taggable_id"], name: "index_taggings_on_tag_id_and_taggable_type_and_taggable_id", unique: true
    t.index ["tag_id"], name: "index_taggings_on_tag_id"
    t.index ["taggable_type", "taggable_id"], name: "index_taggings_on_taggable"
    t.check_constraint "taggable_type IN ('Memory','MemoryResource')", name: "taggings_taggable_type_valid"
  end

  create_table "tags", force: :cascade do |t|
    t.integer "workspace_id", null: false
    t.string "name", null: false
    t.string "normalized_name", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["workspace_id", "normalized_name"], name: "index_tags_on_workspace_id_and_normalized_name", unique: true
    t.index ["workspace_id"], name: "index_tags_on_workspace_id"
  end

  create_table "user_preferences", force: :cascade do |t|
    t.integer "user_id", null: false
    t.string "theme", default: "system"
    t.string "locale"
    t.string "timezone"
    t.string "docs_mode"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.json "notification_preferences", default: {"notification_types" => {"security" => true, "account_access" => true, "workspace_activity" => true, "project_activity" => true, "billing" => true}, "delivery_methods" => {"in_app" => {"enabled" => true}, "email" => {"enabled" => true, "frequency" => "instant"}}, "quiet_hours" => {"enabled" => false, "start" => "22:00", "end" => "07:00", "allow_urgent" => true, "active_days" => ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]}, "retention_days" => 90}, null: false
    t.datetime "digest_next_due_at"
    t.datetime "digest_last_sent_at"
    t.index ["digest_next_due_at"], name: "index_user_preferences_on_digest_next_due_at", where: "digest_next_due_at IS NOT NULL"
    t.index ["user_id"], name: "index_user_preferences_on_user_id", unique: true
  end

  create_table "users", force: :cascade do |t|
    t.string "email_address", null: false
    t.string "password_digest"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "first_name"
    t.string "last_name"
    t.datetime "locked_at"
    t.integer "failed_login_attempts", default: 0, null: false
    t.string "pending_email"
    t.string "pending_email_token"
    t.datetime "pending_email_sent_at"
    t.string "avatar_source", default: "initials", null: false
    t.boolean "has_gravatar", default: false, null: false
    t.integer "primary_color", default: 210
    t.json "last_known_browsers", default: [], null: false
    t.integer "personal_workspace_id"
    t.datetime "onboarded_at"
    t.string "webauthn_handle"
    t.datetime "passkey_prompt_seen_at"
    t.datetime "suspended_at"
    t.datetime "deleted_at"
    t.datetime "deletion_requested_at"
    t.boolean "deletion_removes_name", default: false, null: false
    t.datetime "code_of_conduct_accepted_at"
    t.index ["deletion_requested_at"], name: "index_users_on_deletion_requested_at", where: "deletion_requested_at IS NOT NULL AND deleted_at IS NULL"
    t.index ["email_address"], name: "index_users_on_email_address", unique: true
    t.index ["pending_email_token"], name: "index_users_on_pending_email_token", unique: true
    t.index ["personal_workspace_id"], name: "index_users_on_personal_workspace_id"
    t.index ["personal_workspace_id"], name: "index_users_on_personal_workspace_id_unique", unique: true, where: "personal_workspace_id IS NOT NULL"
    t.index ["webauthn_handle"], name: "index_users_on_webauthn_handle", unique: true
  end

  create_table "webauthn_challenges", force: :cascade do |t|
    t.string "challenge", null: false
    t.string "purpose", null: false
    t.integer "user_id"
    t.datetime "expires_at", null: false
    t.datetime "consumed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["challenge"], name: "index_webauthn_challenges_on_challenge", unique: true
    t.index ["user_id"], name: "index_webauthn_challenges_on_user_id"
  end

  create_table "webauthn_credentials", force: :cascade do |t|
    t.integer "user_id", null: false
    t.string "external_id", null: false
    t.string "public_key", null: false
    t.integer "sign_count", default: 0, null: false
    t.string "nickname"
    t.datetime "last_used_at"
    t.datetime "verified_at"
    t.datetime "discarded_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["external_id"], name: "index_webauthn_credentials_on_external_id", unique: true
    t.index ["user_id"], name: "index_webauthn_credentials_on_user_id"
  end

  create_table "workspace_join_links", force: :cascade do |t|
    t.integer "workspace_id", null: false
    t.integer "created_by_id", null: false
    t.datetime "revoked_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "token_digest", null: false
    t.datetime "expires_at", null: false
    t.index ["created_by_id"], name: "index_workspace_join_links_on_created_by_id"
    t.index ["token_digest"], name: "index_workspace_join_links_on_token_digest", unique: true
    t.index ["workspace_id", "revoked_at"], name: "index_workspace_join_links_on_workspace_id_and_revoked_at"
    t.index ["workspace_id"], name: "index_workspace_join_links_unique_active_per_workspace", unique: true, where: "revoked_at IS NULL"
  end

  create_table "workspaces", force: :cascade do |t|
    t.string "name", null: false
    t.string "slug", null: false
    t.string "plan", default: "free", null: false
    t.integer "max_members", default: 5, null: false
    t.integer "max_projects", default: 3, null: false
    t.datetime "discarded_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "personal", default: false, null: false
    t.string "logo_source", default: "initials", null: false
    t.integer "primary_color", default: 210
    t.string "join_policy", default: "invite", null: false
    t.datetime "archived_at"
    t.datetime "suspended_at"
    t.string "default_member_preset", default: "contributor", null: false
    t.boolean "anonymous_posting", default: false, null: false
    t.text "welcome"
    t.text "invitation_message"
    t.json "file_limits", default: {}, null: false
    t.index ["archived_at"], name: "index_workspaces_on_archived_at"
    t.index ["discarded_at"], name: "index_workspaces_on_discarded_at"
    t.index ["join_policy"], name: "index_workspaces_on_join_policy"
    t.index ["slug"], name: "index_workspaces_on_slug", unique: true
    t.index ["suspended_at"], name: "index_workspaces_on_suspended_at"
    t.check_constraint "default_member_preset IN ('contributor','participant','reader')", name: "workspaces_default_member_preset_valid"
  end

  add_foreign_key "access_requests", "users", column: "admitted_by_id", on_delete: :nullify
  add_foreign_key "access_requests", "users", column: "declined_by_id", on_delete: :nullify
  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "activity_logs", "workspaces"
  add_foreign_key "authentications", "users"
  add_foreign_key "author_reveals", "memories", on_delete: :nullify
  add_foreign_key "author_reveals", "users", column: "revealed_author_id", on_delete: :restrict
  add_foreign_key "author_reveals", "users", column: "revealed_by_id", on_delete: :restrict
  add_foreign_key "author_reveals", "workspaces", on_delete: :cascade
  add_foreign_key "block_prompts", "users", column: "blocked_id", on_delete: :cascade
  add_foreign_key "block_prompts", "users", on_delete: :cascade
  add_foreign_key "block_prompts", "workspaces", on_delete: :cascade
  add_foreign_key "block_reports", "users", column: "reported_id", on_delete: :restrict
  add_foreign_key "block_reports", "users", column: "reporter_id", on_delete: :restrict
  add_foreign_key "block_reports", "users", column: "resolved_by_id", on_delete: :restrict
  add_foreign_key "block_reports", "workspaces", on_delete: :cascade
  add_foreign_key "blocks", "users", column: "blocked_id", on_delete: :cascade
  add_foreign_key "blocks", "users", column: "blocker_id", on_delete: :cascade
  add_foreign_key "blocks", "workspaces", on_delete: :cascade
  add_foreign_key "client_accesses", "projects"
  add_foreign_key "client_accesses", "users"
  add_foreign_key "code_of_conduct_acceptances", "users"
  add_foreign_key "code_of_conduct_acceptances", "workspaces"
  add_foreign_key "comments", "memories", on_delete: :cascade
  add_foreign_key "comments", "users", column: "author_id", on_delete: :restrict
  add_foreign_key "embeds", "users", column: "creator_id", on_delete: :nullify
  add_foreign_key "embeds", "workspaces"
  add_foreign_key "flags", "users", column: "flagged_author_id", on_delete: :restrict
  add_foreign_key "flags", "users", column: "flagger_id", on_delete: :restrict
  add_foreign_key "flags", "users", column: "hidden_author_id", on_delete: :restrict
  add_foreign_key "flags", "users", column: "resolved_by_id", on_delete: :restrict
  add_foreign_key "flags", "workspaces", on_delete: :cascade
  add_foreign_key "invitation_blocks", "users", column: "inviter_id"
  add_foreign_key "invitations", "roles"
  add_foreign_key "invitations", "users", column: "accepted_by_id"
  add_foreign_key "invitations", "users", column: "invited_by_id"
  add_foreign_key "longer_video_requests", "stored_files", on_delete: :nullify
  add_foreign_key "longer_video_requests", "users", column: "decided_by_id", on_delete: :nullify
  add_foreign_key "longer_video_requests", "users", on_delete: :cascade
  add_foreign_key "longer_video_requests", "workspaces", on_delete: :cascade
  add_foreign_key "memberships", "roles"
  add_foreign_key "memberships", "users"
  add_foreign_key "memberships", "workspaces"
  add_foreign_key "memories", "users", column: "author_id", on_delete: :restrict
  add_foreign_key "memories", "workspaces"
  add_foreign_key "memory_accesses", "memories", on_delete: :cascade
  add_foreign_key "memory_accesses", "users", on_delete: :cascade
  add_foreign_key "memory_links", "memories", column: "downstream_id", on_delete: :cascade
  add_foreign_key "memory_links", "memories", column: "upstream_id", on_delete: :cascade
  add_foreign_key "memory_links", "workspaces"
  add_foreign_key "memory_resources", "memories"
  add_foreign_key "memory_resources", "memories", column: "kept_as_memory_id", on_delete: :nullify
  add_foreign_key "memory_resources", "photos"
  add_foreign_key "memory_resources", "users", column: "contributor_id", on_delete: :restrict
  add_foreign_key "mentions", "memory_resources", on_delete: :cascade
  add_foreign_key "mentions", "users", column: "mentioned_by_id", on_delete: :cascade
  add_foreign_key "mentions", "users", column: "mentioned_user_id", on_delete: :cascade
  add_foreign_key "noticed_notifications", "noticed_events", column: "event_id", on_delete: :cascade
  add_foreign_key "operator_interventions", "users", column: "appointed_id", on_delete: :restrict
  add_foreign_key "operator_interventions", "users", column: "operator_id", on_delete: :restrict
  add_foreign_key "operator_interventions", "users", column: "removed_id", on_delete: :restrict
  add_foreign_key "operator_interventions", "workspaces", on_delete: :cascade
  add_foreign_key "operatorships", "users"
  add_foreign_key "operatorships", "users", column: "granted_by_id"
  add_foreign_key "personal_hides", "memories", on_delete: :cascade
  add_foreign_key "personal_hides", "memory_resources", on_delete: :cascade
  add_foreign_key "personal_hides", "users", on_delete: :cascade
  add_foreign_key "photos", "users", column: "owner_id"
  add_foreign_key "project_memberships", "projects"
  add_foreign_key "project_memberships", "users"
  add_foreign_key "projects", "users", column: "created_by_id"
  add_foreign_key "projects", "workspaces"
  add_foreign_key "reauthentication_challenges", "users"
  add_foreign_key "removal_requests", "memory_resources", on_delete: :nullify
  add_foreign_key "removal_requests", "users", column: "decided_by_id", on_delete: :restrict
  add_foreign_key "removal_requests", "users", column: "hidden_author_id", on_delete: :restrict
  add_foreign_key "removal_requests", "users", column: "requester_id", on_delete: :restrict
  add_foreign_key "removal_requests", "users", column: "resource_author_id", on_delete: :restrict
  add_foreign_key "removal_requests", "workspaces", on_delete: :cascade
  add_foreign_key "resources", "projects"
  add_foreign_key "resources", "users", column: "created_by_id"
  add_foreign_key "roles", "workspaces"
  add_foreign_key "sessions", "users"
  add_foreign_key "stored_files", "stored_files", column: "copied_from_id", on_delete: :nullify
  add_foreign_key "stored_files", "stored_files", column: "parent_id"
  add_foreign_key "stored_files", "users", column: "copied_by_id", on_delete: :nullify
  add_foreign_key "stored_files", "users", column: "uploader_id", on_delete: :restrict
  add_foreign_key "stored_files", "workspaces"
  add_foreign_key "taggings", "tags", on_delete: :cascade
  add_foreign_key "taggings", "users", column: "added_by_id", on_delete: :restrict
  add_foreign_key "tags", "workspaces", on_delete: :cascade
  add_foreign_key "user_preferences", "users"
  add_foreign_key "users", "workspaces", column: "personal_workspace_id", on_delete: :nullify
  add_foreign_key "webauthn_challenges", "users"
  add_foreign_key "webauthn_credentials", "users"
  add_foreign_key "workspace_join_links", "users", column: "created_by_id"
  add_foreign_key "workspace_join_links", "workspaces"
end
