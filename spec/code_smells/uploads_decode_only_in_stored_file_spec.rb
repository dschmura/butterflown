require "rails_helper"

# The app never decodes an upload outside app/models/stored_file/ and the Hot Cell clients (/docs/developer/stored-files).
RSpec.describe "Code smell: uploads are decoded only in StoredFile" do
  decoder = /Vips::Image|ImageProcessing::|mini_?magick|Marcel::MimeType\.for|exiftool|qpdf|rsvg|ffmpeg|ffprobe/i
  allowed = %w[app/models/stored_file/ app/lib/stored_files/hot_cell/]
  # A reviewed site outside those, path => the one-line reason it may decode.
  listed = {
    "app/models/memory_resource/photo/cleaning.rb" => "a memory photo's own cleaning, which predates StoredFile; see /docs/developer/memories"
  }

  sites = lambda do |*globs|
    globs.flat_map { |glob| Dir.glob(glob, base: Rails.root) }.sort.flat_map do |path|
      Rails.root.join(path).each_line.with_index(1).filter_map { |line, number| "#{path}:#{number}" if line.match?(decoder) }
    end
  end
  unclassified = ->(found) { found.reject { |site| site.start_with?(*allowed) || listed.key?(site.split(":").first) } }
  app_sites = -> { sites.call("app/**/*.{rb,erb,rake}", "lib/**/*.{rb,erb,rake}") }

  it "classifies every decoding site under app/ and lib/" do
    expect(unclassified.call(app_sites.call)).to eq([]),
      "decode an upload in app/models/stored_file/ or the cell; a site that must stay goes in `listed` with its reason"
  end

  it "sees the decoding sites StoredFile has, so an empty scan is not a pass" do
    expect(app_sites.call).to include(a_string_starting_with("app/models/stored_file/cleaning.rb:"))
  end

  it "lists only sites that still decode" do
    expect(listed.keys - app_sites.call.map { |site| site.split(":").first }).to eq([])
  end

  it "fails on a site outside the allowlist" do
    expect(unclassified.call(sites.call("spec/fixtures/code_smells/**/*.rb"))).to eq([ "spec/fixtures/code_smells/decodes_an_upload.rb:2", "spec/fixtures/code_smells/decodes_an_upload.rb:3" ])
  end
end
