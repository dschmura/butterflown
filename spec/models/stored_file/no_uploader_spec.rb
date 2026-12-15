require "rails_helper"

RSpec.describe StoredFile do
  def shared_document_figure
    project = create(:project, clientside_enabled: true)
    resource = create(:resource, project:, status: "published", shared_with_client: true)
    member = add_member(project.workspace).user
    create(:project_membership, project:, user: member)
    client = create(:client_access, project:).user
    figure = create(:stored_file, uploader: nil, holder: resource.resourceable, workspace: project.workspace, state: "processing")
    [ figure, { creator: resource.created_by, member:, client:, nobody: nil } ]
  end

  describe "with no uploader" do
    it "is saved, with nothing recorded as its uploader" do
      figure, = shared_document_figure

      expect(figure.reload.uploader).to be_nil
    end

    it "serves its original to nobody: not the document's creator, a member, a client, or no one signed in" do
      figure, people = shared_document_figure

      answers = people.transform_values { |user| figure.original_for?(user) }

      expect(answers).to eq(creator: false, member: false, client: false, nobody: false)
    end

    it "previews its upload to nobody, no one signed in included" do
      figure, people = shared_document_figure

      answers = people.transform_values { |user| StoredFilePolicy.new(user, figure).preview? }

      expect(answers).to eq(creator: false, member: false, client: false, nobody: false)
    end

    it "lets nobody show or hide a detail, no one signed in included" do
      figure, people = shared_document_figure

      refused = people.transform_values do |user|
        [ -> { figure.show_detail!("title", by: user) }, -> { figure.hide_detail!("title", by: user) } ].all? do |change|
          change.call
          false
        rescue StoredFile::NotOwner
          true
        end
      end

      expect(refused).to eq(creator: true, member: true, client: true, nobody: true)
    end

    it "is still shown, cleaned, to whoever its document lets see it" do
      figure, people = shared_document_figure
      outsider = add_member(figure.workspace).user

      answers = people.merge(outsider:).transform_values { |user| figure.visible_to?(user) }

      expect(answers).to eq(creator: true, member: true, client: true, nobody: false, outsider: false)
    end

    it "is neither visible nor its original served to no one signed in, when nothing holds it either" do
      loose = create(:stored_file, uploader: nil, workspace: create(:workspace))

      answers = [ loose.visible_to?(nil), loose.original_for?(nil) ]

      expect(answers).to eq([ false, false ])
    end

    it "serves its original to nobody when a user holds it, that user included" do
      holder = create(:user)
      figure = create(:stored_file, uploader: nil, holder:)

      expect(figure.original_for?(holder)).to be(false)
    end
  end

  it "refuses someone not signed in before asking the holder, whatever the holder would answer" do
    holder = create(:user)
    figure = create(:stored_file, holder:)
    allow(holder).to receive_messages(stored_file_visible_to?: true, stored_file_original_for?: true)

    answers = [ figure.visible_to?(nil), figure.original_for?(nil) ]

    expect(answers).to eq([ false, false ])
  end

  it "shows a file with an uploader to no one signed in, held or not" do
    loose = create(:stored_file)
    held = create(:stored_file, holder: create(:user))

    answers = [ loose.visible_to?(nil), loose.original_for?(nil), held.visible_to?(nil), held.original_for?(nil) ]

    expect(answers).to eq([ false, false, false, false ])
  end
end
