class AddOriginalContentTypeToMemoryResources < ActiveRecord::Migration[8.2]
  def change
    # What a photo's encrypted original was, so its contributor downloads it as such. The file itself is stored as
    # application/octet-stream.
    add_column :memory_resources, :original_content_type, :string
  end
end
