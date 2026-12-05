class AddAuthorAnswerToRemovalRequests < ActiveRecord::Migration[8.2]
  def change
    # The author's "kept" and their note, kept when the request goes on to the admins, who read it as its history.
    change_table :removal_requests, bulk: true do |t|
      t.datetime :author_kept_at
      t.text :author_note
    end
  end
end
