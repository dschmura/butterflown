require "rails_helper"

RSpec.describe StoredFilePolicy do
  it "shows a file to whoever the file says may see it" do
    stored_file = build_stubbed(:stored_file)
    viewer = create(:user)
    allow(stored_file).to receive(:visible_to?).with(viewer).and_return(true)

    expect(described_class.new(viewer, stored_file).show?).to be(true)
  end

  it "refuses a file to whoever the file says may not see it" do
    stored_file = build_stubbed(:stored_file)
    viewer = create(:user)
    allow(stored_file).to receive(:visible_to?).with(viewer).and_return(false)

    expect(described_class.new(viewer, stored_file).show?).to be(false)
  end

  it "gives the original to whoever the file says it is for, and to no one else" do
    stored_file = build_stubbed(:stored_file)
    owner = create(:user)
    other = create(:user)
    allow(stored_file).to receive(:original_for?) { |user| user == owner }

    expect(described_class.new(owner, stored_file).original?).to be(true)
    expect(described_class.new(other, stored_file).original?).to be(false)
  end

  describe "a re-homed file, whose uploader its holder named" do
    def held_by_document(resource, uploader, **attributes)
      create(:stored_file, uploader:, holder: resource.resourceable, workspace: resource.project.workspace, **attributes)
    end

    def original_and_preview(user, stored_file)
      policy = described_class.new(user, stored_file)
      [ stored_file.original_for?(user), policy.original?, policy.preview? ]
    end

    it "gives its original and preview to that uploader only while its holder lets them see it" do
      resource = create(:resource)
      reader = create(:project_membership, project: resource.project).user
      outsider = create(:user)
      rehomed = { "rehomed_from_blob_id" => 1 }

      answers = [ reader, outsider ].map { |uploader| original_and_preview(uploader, held_by_document(resource, uploader, details: rehomed)) }

      expect(answers).to eq([ [ true ] * 3, [ false ] * 3 ])
    end

    it "keeps its poster's original from an uploader its holder hides it from" do
      resource = create(:resource)
      outsider = create(:user)
      video = held_by_document(resource, outsider, kind: "video", details: { "rehomed_from_blob_id" => 1 })
      poster = create(:stored_file, uploader: outsider, parent: video, slot: "poster")

      answers = original_and_preview(outsider, poster)

      expect(answers).to eq([ false ] * 3)
    end

    it "leaves an upload's original and preview with whoever sent it, though its holder hides it from them since" do
      outsider = create(:user)
      upload = held_by_document(create(:resource), outsider)

      answers = original_and_preview(outsider, upload)

      expect(answers).to eq([ true ] * 3)
    end
  end

  it "takes an upload's bytes from its uploader alone, and from no one for a file with no uploader" do
    stored_file = build_stubbed(:stored_file)
    without_uploader = build_stubbed(:stored_file, uploader: nil)

    expect(described_class.new(stored_file.uploader, stored_file).upload?).to be(true)
    expect(described_class.new(build_stubbed(:user), stored_file).upload?).to be(false)
    expect(described_class.new(nil, without_uploader).upload?).to be(false)
  end

  it "lets the file's owner change its details and description" do
    stored_file = create(:stored_file)

    expect(described_class.new(stored_file.uploader, stored_file).update?).to be(true)
  end

  it "refuses the change to an owner who may no longer see the file" do
    workspace = create(:workspace)
    uploader = add_member(workspace).user
    logo = create(:stored_file, holder: workspace, workspace:, uploader:)
    workspace.memberships.find_by!(user: uploader).destroy!

    expect(logo.visible_to?(uploader)).to be(false)
    expect(described_class.new(uploader, logo).update?).to be(false)
  end

  it "refuses the change to a reader who may see the file but does not own it" do
    workspace = create(:workspace)
    logo = create(:stored_file, holder: workspace, workspace:)
    reader = add_member(workspace).user

    expect(logo.visible_to?(reader)).to be(true)
    expect(described_class.new(reader, logo).update?).to be(false)
  end

  it "refuses the change to everyone, no one signed in included, when the file has no uploader" do
    stored_file = create(:stored_file, uploader: nil)

    expect(described_class.new(create(:user), stored_file).update?).to be(false)
    expect(described_class.new(nil, stored_file).update?).to be(false)
  end
end
