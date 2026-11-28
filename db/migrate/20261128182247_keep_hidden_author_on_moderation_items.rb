class KeepHiddenAuthorOnModerationItems < ActiveRecord::Migration[8.2]
  def change
    # The author of an anonymous memory is part of every item about it, someone else's perspective
    # included, and stays so once the memory is gone.
    add_reference :flags, :hidden_author, foreign_key: { to_table: :users, on_delete: :restrict }
    add_reference :removal_requests, :hidden_author, foreign_key: { to_table: :users, on_delete: :restrict }
  end
end
