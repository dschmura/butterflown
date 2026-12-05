require "rails_helper"

RSpec.describe MemoryAccess, type: :model do
  it "names a current member of the memory's community" do
    memory = create(:memory, visibility: "specific_people")

    person = create(:membership, workspace: memory.workspace).user

    expect(MemoryAccess.new(memory: memory, user: person)).to be_valid
  end

  it "refuses someone outside the community, or who has left it" do
    memory = create(:memory, visibility: "specific_people")

    outsider = create(:user)
    leaver = create(:membership, :deactivated, workspace: memory.workspace).user

    [ outsider, leaver ].each do |person|
      expect(MemoryAccess.new(memory: memory, user: person).tap(&:validate).errors).to be_added(:user, :not_a_member)
    end
  end

  it "tells the author only that someone isn't a member, even someone they blocked" do
    memory = create(:memory, visibility: "specific_people")

    membership = create(:membership, workspace: memory.workspace)
    leaver = membership.user
    Block.create!(workspace: memory.workspace, blocker: memory.author, blocked: leaver)
    membership.update_columns(discarded_at: Time.current)

    expect(MemoryAccess.new(memory: memory, user: leaver).tap(&:validate).errors.details[:user]).to eq([ { error: :not_a_member } ])
  end

  it "names a person once per memory, in the database too" do
    memory = create(:memory, visibility: "specific_people")

    person = create(:membership, workspace: memory.workspace).user
    MemoryAccess.create!(memory: memory, user: person)

    expect(MemoryAccess.new(memory: memory, user: person)).not_to be_valid
    expect { MemoryAccess.new(memory: memory, user: person).save!(validate: false) }.to raise_error(ActiveRecord::RecordNotUnique)
  end

  it "goes with the memory" do
    memory = create(:memory, visibility: "specific_people")

    person = create(:membership, workspace: memory.workspace).user
    MemoryAccess.create!(memory: memory, user: person)

    expect { memory.destroy! }.to change(MemoryAccess, :count).by(-1)
  end
end
