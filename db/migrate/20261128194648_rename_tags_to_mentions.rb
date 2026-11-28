class RenameTagsToMentions < ActiveRecord::Migration[8.2]
  # People on a memory are mentions; "tag" now means a keyword. Nothing is live, so this is a plain rename.
  def change
    remove_check_constraint :tags, "(tagged_user_id IS NULL) <> (typed_name IS NULL)", name: "tags_person_or_name"
    remove_check_constraint :tags, "state IN ('pending','approved','unnamed')", name: "tags_state_valid"

    rename_table :tags, :mentions
    rename_column :mentions, :tagged_user_id, :mentioned_user_id
    rename_column :mentions, :tagger_id, :mentioned_by_id

    add_check_constraint :mentions, "(mentioned_user_id IS NULL) <> (typed_name IS NULL)", name: "mentions_person_or_name"
    add_check_constraint :mentions, "state IN ('pending','approved','unnamed')", name: "mentions_state_valid"

    remove_check_constraint :memberships, "tag_setting IN ('approve','okay')", name: "memberships_tag_setting_valid"
    rename_column :memberships, :tag_setting, :mention_setting
    add_check_constraint :memberships, "mention_setting IN ('approve','okay')", name: "memberships_mention_setting_valid"
  end
end
