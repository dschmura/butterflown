require "rails_helper"

RSpec.describe Purgeable do
  def cutoff = 30.days.ago

  def workspace_of(record)
    case record
    when Workspace then record
    when Project then record.workspace
    else record.project.workspace
    end
  end

  def deleted(factory, ago) = create(factory).tap { it.update_columns(discarded_at: ago.ago) }

  it "is only for documents, projects and workspaces, never a membership, a client's access, a passkey or an operator" do
    Rails.application.eager_load!

    expect(ApplicationRecord.descendants.select { it.include?(described_class) }).to contain_exactly(Resource, Project, Workspace)
  end

  [ Resource, Project, Workspace ].each do |model|
    describe model.name do
      it "finds only what was deleted before the cutoff" do
        factory = model.model_name.singular.to_sym
        old = deleted(factory, 31.days)
        deleted(factory, 29.days)
        create(factory)

        expect(model.purgeable(cutoff)).to contain_exactly(old)
      end

      it "destroys it" do
        record = deleted(model.model_name.singular.to_sym, 31.days)

        expect(record.purge!(before: cutoff)).to be(true)
        expect(model.exists?(record.id)).to be(false)
      end

      it "keeps one brought back after it was found" do
        record = deleted(model.model_name.singular.to_sym, 31.days)
        model.find(record.id).undiscard!

        expect(record.purge!(before: cutoff)).to be(false)
        expect(model.exists?(record.id)).to be(true)
      end

      it "keeps one whose workspace is locked" do
        record = deleted(model.model_name.singular.to_sym, 31.days)
        Workspace.find(workspace_of(record).id).suspend!

        expect(record.purge!(before: cutoff)).to be(false)
        expect(model.exists?(record.id)).to be(true)
      end

      it "answers false for one already gone" do
        record = deleted(model.model_name.singular.to_sym, 31.days)
        model.find(record.id).destroy!

        expect(record.purge!(before: cutoff)).to be(false)
      end
    end
  end

  it "keeps the workspace everyone signs up into, even one deleted before it became that" do
    workspace = deleted(:workspace, 31.days)
    allow_any_instance_of(Workspace).to receive(:home?).and_return(true)

    expect(workspace.purge!(before: cutoff)).to be(false)
  end

  it "takes a project's documents each in a write of its own, so the first stays gone when the second fails" do
    project = deleted(:project, 31.days)
    first, second = Array.new(2) { create(:resource, project:) }
    allow_any_instance_of(Resource).to receive(:destroy!).and_wrap_original do |destroy|
      raise ActiveRecord::RecordNotDestroyed if destroy.receiver.id == second.id

      destroy.call
    end

    expect { project.purge!(before: cutoff) }.to raise_error(ActiveRecord::RecordNotDestroyed)

    expect(Resource.where(project_id: project.id)).to contain_exactly(second)
    expect(Resource.exists?(first.id)).to be(false)
  end

  it "keeps the documents of a project brought back after it was found" do
    project = deleted(:project, 31.days)
    resource = create(:resource, project:)
    Project.find(project.id).undiscard!

    project.purge!(before: cutoff)

    expect(Resource.exists?(resource.id)).to be(true)
  end
end
