require "rails_helper"

RSpec.describe "Lakeside School development seeds", :photos do
  def plant
    load Rails.root.join("db/seeds/lakeside.rb")
    LakesideSeeds.plant!
  end

  def planted = Workspace.find_by!(slug: LakesideSeeds::SLUG)

  def person(first_name) = User.find_by!(email_address: LakesideSeeds.email_for(first_name))

  it "plants a community with people in every role and preset, each able to sign in by password" do
    plant

    memberships = planted.memberships.includes(:role, :user)
    expect(memberships.map { |m| m.role.slug }).to include("owner", "admin", "member", "viewer")
    expect(memberships.filter_map(&:preset)).to include("contributor", "participant", "reader")
    expect(person("Ana").authenticate(LakesideSeeds::PASSWORD)).to eq(person("Ana"))
    expect(person("Ana").authentications.find_by(provider: "email").verified_at).to be_present
  end

  it "gives everyone an address on the reserved .test domain, which no mail can reach" do
    plant

    addresses = planted.memberships.includes(:user).map { |membership| membership.user.email_address }
    expect(addresses.size).to eq(LakesideSeeds::PEOPLE.size)
    expect(addresses).to all(end_with(".test"))
  end

  it "plants memories of every visibility, an anonymous one, and one by someone who has since left" do
    plant

    memories = Memory.where(workspace: planted)
    expect(memories.distinct.pluck(:visibility)).to contain_exactly("only_me", "specific_people", "community")
    expect(memories.where(anonymous: true)).to exist
    gone = planted.memberships.find_by!(user: person("Sam"))
    expect(gone).to be_discarded
    expect(memories.where(author: person("Sam"))).to exist
  end

  it "runs its photos through the real cleaning, with alt text, and keeps their location out" do
    plant

    photos = MemoryResource.joins(:memory).where(memories: { workspace_id: planted.id }, kind: "photo")
    expect(photos).not_to be_empty
    photos.each do |photo|
      expect(photo).to be_ready_to_serve
      expect(photo.alt_text).to be_present
      expect(embedded_location?(photo.photo.download)).to be(false)
    end
  end

  it "plants reflections, comments under memories and reflections, an approved mention and a content warning" do
    plant

    resources = MemoryResource.joins(:memory).where(memories: { workspace_id: planted.id })
    expect(resources.select(&:reflection?)).not_to be_empty
    comments = Comment.where(memory: Memory.where(workspace: planted))
    expect(comments.map(&:commentable_type).uniq).to contain_exactly("Memory", "MemoryResource")
    expect(Mention.approved.where(memory_resource: resources, mentioned_user: person("Ben"))).to exist
    expect(resources.where.not(content_warning: nil)).to exist
    written = resources.where(kind: "written_reflection")
    expect(written.where.not(body: nil)).not_to exist
    expect(written.map { |part| part.words.body.to_html }).to all(start_with("<p>"))
  end

  it "plants once: a second run changes nothing" do
    plant
    counts = -> { [ User.count, Membership.count, Memory.count, MemoryResource.count, Comment.count, Mention.count ] }
    before = counts.call

    plant

    expect(counts.call).to eq(before)
  end

  it "is planted by db/seeds.rb in development, unless the instance has its one shared community" do
    allow(Rails).to receive(:env).and_return(ActiveSupport::StringInquirer.new("development"))
    allow(TenancyConfig).to receive(:shared?).and_return(false)
    Rails.application.load_seed
    expect(Workspace.where(slug: LakesideSeeds::SLUG)).to exist

    Workspace.where(slug: LakesideSeeds::SLUG).update_all(slug: "planted-before")
    allow(TenancyConfig).to receive(:shared?).and_return(true)
    allow(TenancyConfig).to receive(:shared_workspace_slug).and_return("acme")
    Rails.application.load_seed
    expect(Workspace.where(slug: LakesideSeeds::SLUG)).not_to exist
  end

  it "is never planted in test or production" do
    %w[test production].each do |env|
      allow(Rails).to receive(:env).and_return(ActiveSupport::StringInquirer.new(env))
      allow(TenancyConfig).to receive(:shared?).and_return(false)

      Rails.application.load_seed

      expect(Workspace.where(slug: "lakeside-school")).not_to exist, env
    end
  end
end
