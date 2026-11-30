# frozen_string_literal: true

# For the specs of taking part in a memory: reflecting, commenting, hiding, asking and flagging.
module TakingPartHelpers
  def parsed_page = Nokogiri::HTML(response.body)

  # A memory with words, shared with the whole community unless the example says otherwise.
  def community_memory(community, author, body: "The regatta.", **attrs)
    community.post_memory(author: author, resources: [ { kind: "written_reflection", body: body } ],
      visibility: "community", **attrs).tap(&:save!)
  end

  # A refusal answers on the community's page, in plain words.
  def expect_refused(community)
    expect(response).to redirect_to(workspace_path(community))
    expect(flash[:alert]).to eq(I18n.t("errors.not_authorized"))
  end

  def jpeg_upload(name: "dock.jpg")
    Rack::Test::UploadedFile.new(StringIO.new(jpeg_with_location), "image/jpeg", true, original_filename: name)
  end
end

RSpec.configure do |config|
  config.include TakingPartHelpers, taking_part: true
end
