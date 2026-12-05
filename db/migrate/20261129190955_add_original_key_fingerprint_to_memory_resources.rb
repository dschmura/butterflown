class AddOriginalKeyFingerprintToMemoryResources < ActiveRecord::Migration[8.2]
  def change
    # Which key encrypted a photo's original: the first 8 bytes of a SHA-256 of it, never the key. deploy:check
    # refuses a deploy that no longer holds a key some original needs.
    add_column :memory_resources, :original_key_fingerprint, :string
    add_index :memory_resources, :original_key_fingerprint
  end
end
