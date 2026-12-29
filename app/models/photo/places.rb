class Photo < ApplicationRecord
  # Where several of a person's photos are used, as they may see it themselves: a memory they can't open now is
  # counted, never named, and never says why. See /docs/developer/memories.
  class Places
    def initialize(photos, viewer:)
      @photos = photos
      @viewer = viewer
    end

    # The memories they can open.
    def of(photo) = in_sight.fetch(photo.id, []).map(&:memory)

    def out_of_sight?(photo) = uses.fetch(photo.id, 0) > of(photo).size

    def unused?(photo) = uses.fetch(photo.id, 0).zero?

    # Its author's title for it, when there is one the viewer may read.
    def title_of(memory) = descriptions[memory.id]&.title

    private

    def uses = @uses ||= MemoryResource.where(photo_id: @photos.map(&:id)).group(:photo_id).count

    # Coming back to a community, they open nothing in it until they finish its joining steps.
    def in_sight
      @in_sight ||= MemoryResource.visible_to(@viewer).where(photo_id: @photos.map(&:id))
        .joins(:memory).where.not(memories: { workspace_id: still_joining }).includes(memory: :workspace).order(:id).group_by(&:photo_id)
    end

    def still_joining = Membership.kept.where(user: @viewer).where.not(joining_step: nil).select(:workspace_id)

    def descriptions = @descriptions ||= Memory.describe_for(@viewer, in_sight.values.flatten.map(&:memory).uniq)
  end
end
