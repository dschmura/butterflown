require "rails_helper"

# Memory photos are served only through MemoryPhotosController, which asks visibility on every request; a stock
# blob URL checks nothing, so a link seen once would outlive a hide. See /docs/developer/memories.
RSpec.describe "Code smell: memory photos are served through visibility" do
  stock_url = /\b(rails_blob_(path|url)|rails_representation_(path|url)|rails_storage_proxy_(path|url)|rails_storage_redirect_(path|url)|url_for|polymorphic_url|image_tag)\b[^\n]*\bphoto\b/

  it "never builds a stock Active Storage URL for a memory photo" do
    sources = Dir[Rails.root.join("app/**/*.{rb,erb}")].reject { |file| file.include?("/app/components/ui/") }
    found = sources.flat_map do |file|
      File.readlines(file).each_with_index.filter_map do |line, index|
        "#{file.delete_prefix("#{Rails.root}/")}:#{index + 1}" if line.match?(stock_url)
      end
    end

    expect(found).to be_empty, "These lines build a stock URL for a photo; use memory_photo_path(resource):\n  #{found.join("\n  ")}"
  end

  it "catches the stock helpers it is meant to" do
    expect([ "rails_blob_path(resource.photo)", "url_for(resource.photo)", "image_tag resource.photo" ]).to all(match(stock_url))
    expect("image_tag memory_photo_path(resource)").not_to match(stock_url)
  end
end
