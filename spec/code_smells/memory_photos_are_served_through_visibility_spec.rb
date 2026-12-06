require "rails_helper"

# Memory photos are served only through MemoryPhotosController, which asks visibility on every request; a stock
# blob URL checks nothing, so a link seen once would outlive a hide. See /docs/developer/memories.
RSpec.describe "Code smell: memory photos are served through visibility" do
  # Any stock blob or representation helper, and any signed id: none is needed for a memory photo.
  stock_helper = /\b(rails_(blob|representation|storage_proxy|storage_redirect|service_blob\w*|blob_representation\w*)_(path|url)|signed_id)\b/
  # A generic URL or image helper whose call, across lines, reaches a photo or a memory resource.
  generic_helper = /\b(url_for|image_tag|polymorphic_url|polymorphic_path)\b\s*\(?[^()]*?\b(photo|photo_original|memory_resource|resource\.photo)\b/m

  # The template's direct uploads hand a fresh blob's signed id back to the browser; nothing of a memory's.
  allowed = {
    "app/controllers/direct_uploads_controller.rb" => "the template's direct-upload endpoint",
    "app/helpers/word_files_helper.rb" => "a file in a memory's words, by signed id on its community's checked route",
    "app/views/workspaces/memories/_words_editor.html.erb" => "the editor's preview address, the community's checked route"
  }

  offending = lambda do |source|
    [ stock_helper, generic_helper ].flat_map { |pattern| source.to_enum(:scan, pattern).map { Regexp.last_match.begin(0) } }
      .map { |offset| source[0...offset].count("\n") + 1 }.uniq.sort
  end

  it "never builds a stock Active Storage URL or signed id in the app, components included" do
    found = Dir[Rails.root.join("app/**/*.{rb,erb}")].flat_map do |file|
      path = file.delete_prefix("#{Rails.root}/")
      next [] if allowed.key?(path)

      offending.call(File.read(file)).map { |line| "#{path}:#{line}" }
    end

    expect(found).to be_empty, "Serve a memory photo with memory_photo_path(resource):\n  #{found.join("\n  ")}"
  end

  it "catches a planted offending line, even one split across lines, and lets the right path through" do
    planted = "<%= image_tag(\n  @resource\n    .photo) %>\n<%= rails_blob_path(x) %>\n<%= photo.signed_id %>"

    expect(offending.call(planted)).to eq([ 1, 4, 5 ])
    expect(offending.call("<%= image_tag memory_photo_path(resource) %>")).to be_empty
    expect(offending.call("<%= url_for(resource.photo_original) %>")).to eq([ 1 ])
    expect(offending.call("<%= link_to 'Original', memory_photo_original_path(resource) %>")).to be_empty
  end
end
