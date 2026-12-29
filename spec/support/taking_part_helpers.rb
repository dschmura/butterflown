# frozen_string_literal: true

# For the specs of taking part in a memory: reflecting, commenting, hiding, asking and flagging.
module TakingPartHelpers
  def parsed_page = Nokogiri::HTML(response.body)

  # A memory with words, shared with the whole community unless the example says otherwise.
  def community_memory(community, author, body: "The regatta.", **attrs)
    community.post_memory(author: author, resources: [ { kind: "written_reflection", body: body } ],
      visibility: "community", **attrs).tap(&:save!)
  end

  # A community memory with everything an author may say about the whole of it.
  def carnival(community, author, **attrs)
    community_memory(community, author, title: "Winter Carnival", happened: "1987-24", place: "The pond", **attrs)
  end

  # A memory only its author can see: a draft, which leaving holds for 90 days.
  def private_memory(community, author, body: "A draft.")
    community.post_memory(author: author, resources: [ { kind: "written_reflection", body: body } ], visibility: "only_me").tap(&:save!)
  end

  # A community memory carrying one tag, added by its author.
  def tagged_memory(community, author, name, **attrs)
    community_memory(community, author, **attrs).tap { |memory| memory.tag_with(name, by: author) }
  end

  def tag_named(community, name) = Tag.find_by!(workspace: community, normalized_name: Tag.normalized(name))

  # The memories a page lists as cards, in order, by id.
  def memories_listed = parsed_page.css("[data-memory-card]").map { |card| card["data-memory-card"].to_i }

  # A memory of `by` that follows `to`, saved through the author's own form attribute.
  def following_memory(community, by:, to:, body: "What came after.", **attrs)
    community_memory(community, by, body: body, **attrs).tap do |memory|
      memory.follows_memory_id = to.id
      memory.save!
    end
  end

  # A refusal answers on the community's page, in plain words.
  def expect_refused_on_community_page(community)
    expect(response).to redirect_to(workspace_path(community))
    expect(flash[:alert]).to eq(I18n.t("errors.not_authorized"))
  end

  # Asking for a removal through the form's own fields, as the signed-in member.
  def ask_to_remove(community, resource, recipients: "author", reason: "It names my brother.", hide_from_me: "1")
    post workspace_removal_requests_path(community),
      params: { removal_request: { memory_resource_id: resource.id, recipients: recipients, reason: reason, hide_from_me: hide_from_me } }
  end

  def flag_for_admins(community, type, id, reason: "It mocks a teacher by name.")
    post workspace_flags_path(community), params: { flag: { flaggable_type: type, flaggable_id: id, reason: reason } }
  end

  # A photo on disk, for a browser's file field.
  def jpeg_tempfile(name: "dock.jpg")
    Tempfile.create([ File.basename(name, ".*"), File.extname(name) ], binmode: true).tap { |file| file.write(jpeg_with_location) && file.flush }.path
  end

  def jpeg_upload(name: "dock.jpg")
    Rack::Test::UploadedFile.new(StringIO.new(jpeg_with_location), "image/jpeg", true, original_filename: name)
  end
end

RSpec.configure do |config|
  config.include TakingPartHelpers, taking_part: true
end
