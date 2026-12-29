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
    "app/views/workspaces/memories/_words_editor.html.erb" => "the editor's preview address, for the uploader alone",
    "app/controllers/rich_text_uploads_controller.rb" => "an upload for a document or for a memory's words: a stored file's signed id, never a photo's",
    "app/controllers/stored_files_controller.rb" => "serves stored files, checked by their holder: a memory's words ask visible_to",
    "app/controllers/stored_files/originals_controller.rb" => "serves a stored file's original, checked by its holder: a memory's words give it to its uploader alone",
    "app/controllers/stored_files/previews_controller.rb" => "serves an upload's preview to its uploader alone",
    "app/controllers/workspaces/projects_controller.rb" => "a project's logo",
    "app/lib/identity/stored_original.rb" => "an avatar's or logo's stored original",
    "app/models/rich_text_image.rb" => "a project document's older image; the stock routes refuse any memory blob (RefusesMemoryPhotoBlobs)",
    "app/models/stored_file.rb" => "a stored file's own signed id",
    "app/models/stored_file/rehoming.rb" => "moves older blobs in documents and in a memory's words into stored files",
    "app/views/stored_files/_video_player.html.erb" => "plays a stored video, checked by its holder",
    "app/views/stored_files/_stored_file.html.erb" => "draws a stored file, never a memory photo",
    "app/views/stored_files/details/show.html.erb" => "a stored file's details, checked by its holder",
    "app/views/stored_files/details/_captions.html.erb" => "a stored file's captions, by its signed id, checked by its holder",
    "app/views/stored_files/details/_transcript.html.erb" => "a stored file's transcript, by its signed id, checked by its holder",
    "app/views/workspaces/galleries/_file.html.erb" => "a file in a memory's words, by signed id, checked by its holder, never a memory photo",
    "app/views/stored_files/_set.html.erb" => "draws stored files, served by their holder, never a memory photo",
    "app/views/embeds/_embed.html.erb" => "an embed's thumbnail, a stored file served by its holder, and the embed's own signed id",
    "app/views/workspaces/projects/resources/types/_document_form.html.erb" => "a project document's editor"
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
