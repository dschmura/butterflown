# frozen_string_literal: true

require "rails_helper"

# A rich-text field with no upload route of its own offers no attachments; see /docs/developer/stored-files.
RSpec.describe "Rich-text fields and attachments", type: :helper do
  it "turns attachments off and drops the global upload route when the field has no upload URL" do
    editor = Capybara.string(helper.rich_textarea_tag("note", "<p>Hi</p>")).find("lexxy-editor")

    expect(editor["attachments"]).to eq("false")
    expect(editor["data-direct-upload-url"]).to eq("")
  end

  it "does the same for a field built through the form helper" do
    editor = Capybara.string(helper.rich_text_area(:document, :body)).find("lexxy-editor")

    expect(editor["attachments"]).to eq("false")
    expect(editor["data-direct-upload-url"]).to eq("")
  end

  it "leaves attachments on, with the given upload URL, when the field passes its own" do
    editor = Capybara.string(helper.rich_textarea_tag("note", nil, data: { direct_upload_url: "/projects/1/files" })).find("lexxy-editor")

    expect(editor["data-direct-upload-url"]).to eq("/projects/1/files")
    expect(editor["attachments"]).to be_nil
  end

  it "respects an explicit attachments: true on a field with no upload URL" do
    editor = Capybara.string(helper.rich_textarea_tag("note", nil, attachments: true)).find("lexxy-editor")

    expect(editor["attachments"]).to eq("true")
  end

  it "respects an explicit attachments: false on a field with an upload URL" do
    editor = Capybara.string(helper.rich_textarea_tag("note", nil, attachments: false, data: { direct_upload_url: "/projects/1/files" })).find("lexxy-editor")

    expect(editor["attachments"]).to eq("false")
  end

  it "reads a string-keyed upload URL as given" do
    editor = Capybara.string(helper.rich_textarea_tag("note", nil, "data" => { "direct_upload_url" => "/projects/1/files" })).find("lexxy-editor")

    expect(editor["data-direct-upload-url"]).to eq("/projects/1/files")
    expect(editor["attachments"]).to be_nil
  end

  it "reads a top-level data-direct-upload-url as given" do
    editor = Capybara.string(helper.rich_textarea_tag("note", nil, "data-direct-upload-url": "/projects/1/files")).find("lexxy-editor")

    expect(editor["data-direct-upload-url"]).to eq("/projects/1/files")
    expect(editor["attachments"]).to be_nil
  end
end
