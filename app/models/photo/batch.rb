class Photo < ApplicationRecord
  # Photos added together to a person's own, in no memory yet: each is checked, cleaned and kept or refused by itself,
  # so one bad file doesn't cost the rest. See /docs/developer/memories.
  class Batch
    # Each is cleaned before the page answers, as on a memory's form.
    AT_A_TIME = Memory::Composing::PHOTOS_AT_A_TIME

    Refusal = Data.define(:name, :reason)

    attr_reader :added, :refusals, :left_out

    def initialize(owner:, uploads:)
      @owner = owner
      @uploads = uploads.first(AT_A_TIME)
      @left_out = uploads.size - @uploads.size
      @added = []
      @refusals = []
    end

    # True when every one was added.
    def save
      @uploads.each { |upload| add(upload) }
      refusals.empty? && left_out.zero?
    end

    # One was refused for want of room, so sending more is little use.
    def out_of_room? = @out_of_room == true

    private

    def add(upload)
      photo = Photo.new(owner: @owner, image: upload)
      return added << photo if photo.valid? && keep(photo)

      refusals << Refusal.new(name: upload.original_filename, reason: photo.errors.full_messages.first)
    end

    # Under their row's lock, so two uploads at once can't both take the last of the room.
    def keep(photo)
      @owner.with_lock do
        # An account that finished being deleted meanwhile is never swept again, so nothing may be added to it.
        next photo.errors.add(:owner, :required) && false if @owner.deleted?

        allowance = Allowance.new(@owner)
        next photo.save if photo.bytes_kept <= allowance.left

        @out_of_room = true
        photo.errors.add(:base, :no_room, total: ActiveSupport::NumberHelper.number_to_human_size(allowance.total))
        false
      end
    end
  end
end
