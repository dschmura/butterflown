# frozen_string_literal: true

require "rails_helper"

RSpec.describe PreviewSupport do
  it "makes a placeholder picture a browser can read" do
    uri = described_class.placeholder_image_uri(600, 400, "Forest canopy")

    picture = Nokogiri::XML(Addressable::URI.unencode(uri.delete_prefix("data:image/svg+xml,"))) { |config| config.strict }

    expect(picture.root["width"]).to eq("600")
    expect(picture.text).to eq("Forest canopy")
  end
end
