require "rails_helper"

RSpec.describe Document, "embeds in what is written" do
  include ActiveJob::TestHelper

  def node_for(embed, **attributes) = ActionController::Base.helpers.content_tag("action-text-attachment", "", sgid: embed.attachable_sgid, "content-type": Embed::CONTENT_TYPE, **attributes)

  def document_in(project) = create(:resource, project:, created_by: project.created_by, resourceable: create(:document)).resourceable

  def body_of(document) = document.reload.body.body.to_html

  it "claims the writer's new embed and keeps it on the next save, without what the browser said about it" do
    project = create(:project)
    document = document_in(project)
    embed = create(:embed, creator: project.created_by, workspace: project.workspace)

    document.write("<p>#{node_for(embed, content: "<b>forged</b>", url: "https://evil.test/")}</p>", by: project.created_by, workspace: project.workspace)
    document.write(body_of(document), by: project.created_by, workspace: project.workspace)

    expect(document.embeds.reload).to contain_exactly(embed)
    expect(body_of(document)).to include("<action-text-attachment")
    expect(body_of(document)).not_to match(/forged|evil\.test/)
  end

  it "lets go of an embed the text no longer names" do
    project = create(:project)
    document = document_in(project)
    embed = create(:embed, creator: project.created_by, workspace: project.workspace)
    document.write(node_for(embed), by: project.created_by, workspace: project.workspace)

    document.write("<p>None</p>", by: project.created_by, workspace: project.workspace)

    expect(Embed.exists?(embed.id)).to be(false)
  end

  it "makes its own of one the writer sees in other writing, and leaves the first alone" do
    project = create(:project)
    source, document = document_in(project), document_in(project)
    embed = create(:embed, holder: source, workspace: project.workspace)

    document.write(node_for(embed) * 2, by: project.created_by, workspace: project.workspace)

    made = document.embeds.reload.sole
    expect(made).to have_attributes(media_key: embed.media_key, state: "waiting", creator: project.created_by)
    expect(made).not_to eq(embed)
    expect(source.embeds).to contain_exactly(embed)
    expect(body_of(document).scan(made.attachable_sgid).size).to eq(2)
    expect(Embed::FetchJob).to have_been_enqueued.with(made)
  end

  it "drops one the writer can't see, whoever waits with it or holds it" do
    project = create(:project)
    document = document_in(project)
    waiting = create(:embed, workspace: project.workspace)
    elsewhere = create(:embed, holder: document_in(create(:project)))

    document.write("<p>Text</p>#{node_for(waiting)}#{node_for(elsewhere)}", by: project.created_by, workspace: project.workspace)

    expect(body_of(document)).to eq("<p>Text</p>")
    expect([ waiting, elsewhere ].map { it.reload.holder }).not_to include(document)
  end

  it "becomes a link, not a new embed, where the workspace turned embeds off, and one already there stays" do
    project = create(:project)
    source, document = document_in(project), document_in(project)
    embed = create(:embed, holder: source, workspace: project.workspace)
    project.workspace.update!(file_limits: { "embed" => { "enabled" => false } })

    document.write(node_for(embed), by: project.created_by, workspace: project.workspace)
    source.write(node_for(embed), by: project.created_by, workspace: project.workspace)

    expect(body_of(document)).to eq(%(<a href="#{embed.page_url}">#{embed.page_url}</a>))
    expect(source.embeds.reload).to contain_exactly(embed)
  end

  it "becomes a link when the writer made it in another workspace and this one turned embeds off" do
    project = create(:project)
    document = document_in(project)
    project.workspace.update!(file_limits: { "embed" => { "enabled" => false } })
    embed = create(:embed, creator: project.created_by, workspace: create(:workspace))

    document.write(node_for(embed), by: project.created_by, workspace: project.workspace)

    expect(body_of(document)).to eq(%(<a href="#{embed.page_url}">#{embed.page_url}</a>))
    expect(embed.reload.holder).to be_nil
  end

  it "makes its own of one the writer made in another workspace" do
    project = create(:project)
    document = document_in(project)
    embed = create(:embed, creator: project.created_by, workspace: create(:workspace))

    document.write(node_for(embed), by: project.created_by, workspace: project.workspace)

    expect(document.embeds.reload.sole).to have_attributes(media_key: embed.media_key, workspace: project.workspace)
  end

  it "spends the writer's budget of new files on each one it makes again" do
    project = create(:project)
    document = document_in(project)
    embed = create(:embed, holder: document_in(project), workspace: project.workspace)
    allow(StoredFile::NewFileBudget).to receive(:spend).with(project.created_by, 1).and_return(false)

    document.write(node_for(embed), by: project.created_by, workspace: project.workspace)

    expect(document.errors.details[:body]).to eq([ { error: :new_files_spent } ])
    expect(document.embeds.reload).to be_empty
  end

  it "asks about an embed again on a save a day later" do
    project = create(:project)
    document = document_in(project)
    embed = create(:embed, holder: document, workspace: project.workspace, checked_at: 2.days.ago)

    document.write(node_for(embed), by: project.created_by, workspace: project.workspace)

    expect(Embed::FetchJob).to have_been_enqueued.with(embed)
  end
end
