class RemoveOauthTokensFromAuthentications < ActiveRecord::Migration[8.2]
  # Ships a release after the code that ignores the columns, so no running server still writes them.
  def change
    remove_column :authentications, :oauth_token, :string
    remove_column :authentications, :oauth_refresh_token, :string
    remove_column :authentications, :oauth_expires_at, :datetime
  end
end
