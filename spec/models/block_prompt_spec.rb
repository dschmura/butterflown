require "rails_helper"

# Someone blocked in one community, met again in another: asked once, privately, whether to block them there too.
# /docs/developer/blocks
RSpec.describe BlockPrompt, type: :model, community_members: true do
  def due(here:, viewer:) = described_class.due_for(viewer, here).map(&:user)

  it "asks about someone the viewer blocked in another community who is a member here" do
    here = lakeside
    elsewhere = create(:workspace, name: "Northside Choir")
    viewer = person_in(here, "Ana", "Ruiz")
    ben = person_in(here, "Ben", "Okafor")
    create(:membership, workspace: elsewhere, user: viewer)
    create(:membership, workspace: elsewhere, user: ben)

    Block.create!(workspace: elsewhere, blocker: viewer, blocked: ben)

    expect(due(here:, viewer:)).to eq([ ben ])
  end

  it "doesn't ask when the block already covers here: made here, or made for every community" do
    here = lakeside
    elsewhere = create(:workspace, name: "Northside Choir")
    viewer = person_in(here, "Ana", "Ruiz")
    ben = person_in(here, "Ben", "Okafor")
    create(:membership, workspace: elsewhere, user: viewer)
    create(:membership, workspace: elsewhere, user: ben)

    Block.create!(workspace: elsewhere, blocker: viewer, blocked: ben)
    Block.create!(workspace: here, blocker: viewer, blocked: ben)
    expect(due(here:, viewer:)).to be_empty

    Block.where(workspace: here).delete_all
    Block.update_all(everywhere: true)
    expect(due(here:, viewer:)).to be_empty
  end

  it "asks only once, whatever the answer" do
    here = lakeside
    elsewhere = create(:workspace, name: "Northside Choir")
    viewer = person_in(here, "Ana", "Ruiz")
    ben = person_in(here, "Ben", "Okafor")
    create(:membership, workspace: elsewhere, user: viewer)
    create(:membership, workspace: elsewhere, user: ben)

    Block.create!(workspace: elsewhere, blocker: viewer, blocked: ben)
    described_class.answer!(user: viewer, workspace: here, blocked: ben, block: false)

    expect(due(here:, viewer:)).to be_empty
    expect(Block.where(workspace: here)).to be_empty
  end

  it "blocks them here when the answer is yes, and doesn't ask again after an unblock" do
    here = lakeside
    elsewhere = create(:workspace, name: "Northside Choir")
    viewer = person_in(here, "Ana", "Ruiz")
    ben = person_in(here, "Ben", "Okafor")
    create(:membership, workspace: elsewhere, user: viewer)
    create(:membership, workspace: elsewhere, user: ben)

    Block.create!(workspace: elsewhere, blocker: viewer, blocked: ben)
    described_class.answer!(user: viewer, workspace: here, blocked: ben, block: true)

    expect(Block.find_by!(workspace: here, blocker: viewer).blocked).to eq(ben)
    Block.where(workspace: here).delete_all
    expect(due(here:, viewer:)).to be_empty
  end

  it "doesn't ask about someone who isn't a member here, or has left" do
    here = lakeside
    elsewhere = create(:workspace, name: "Northside Choir")
    viewer = person_in(here, "Ana", "Ruiz")
    ben = person_in(here, "Ben", "Okafor")
    create(:membership, workspace: elsewhere, user: viewer)
    create(:membership, workspace: elsewhere, user: ben)

    cleo = create(:user, first_name: "Cleo", last_name: "Marsh")
    create(:membership, workspace: elsewhere, user: cleo)
    Block.create!(workspace: elsewhere, blocker: viewer, blocked: cleo)
    Block.create!(workspace: elsewhere, blocker: viewer, blocked: ben)
    membership_of(ben, here).leave!

    expect(due(here:, viewer:)).to be_empty
  end

  it "never asks the person blocked, nor anyone else" do
    here = lakeside
    elsewhere = create(:workspace, name: "Northside Choir")
    viewer = person_in(here, "Ana", "Ruiz")
    ben = person_in(here, "Ben", "Okafor")
    create(:membership, workspace: elsewhere, user: viewer)
    create(:membership, workspace: elsewhere, user: ben)

    Block.create!(workspace: elsewhere, blocker: viewer, blocked: ben)

    expect(described_class.due_for(ben, here)).to be_empty
    expect(described_class.due_for(person_in(here, "Dev", "Patel"), here)).to be_empty
  end

  it "says which communities the block was made in" do
    here = lakeside
    elsewhere = create(:workspace, name: "Northside Choir")
    viewer = person_in(here, "Ana", "Ruiz")
    ben = person_in(here, "Ben", "Okafor")
    create(:membership, workspace: elsewhere, user: viewer)
    create(:membership, workspace: elsewhere, user: ben)

    Block.create!(workspace: elsewhere, blocker: viewer, blocked: ben)

    expect(described_class.blocked_in(viewer, [ ben ], except: here)).to eq(ben.id => [ "Northside Choir" ])
  end

  it "refuses an answer about someone not due, saving nothing" do
    here = lakeside
    elsewhere = create(:workspace, name: "Northside Choir")
    viewer = person_in(here, "Ana", "Ruiz")
    ben = person_in(here, "Ben", "Okafor")
    create(:membership, workspace: elsewhere, user: viewer)
    create(:membership, workspace: elsewhere, user: ben)

    expect { described_class.answer!(user: viewer, workspace: here, blocked: ben, block: true) }
      .to raise_error(ActiveRecord::RecordNotFound)
    expect(described_class.count + Block.where(workspace: here).count).to eq(0)
  end
end
