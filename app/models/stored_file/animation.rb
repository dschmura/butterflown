class StoredFile < ApplicationRecord
  # See /docs/developer/files-images.
  module Animation
    extend ActiveSupport::Concern

    DETAILS = %w[frame_count animated].freeze

    included do
      has_one_attached :animation
      validates :animation, content_type: [ AnimationCleaning::CONTENT_TYPE ], size: { less_than_or_equal_to: -> { StoredFiles.largest_size } }
    end

    # Read from the details, so a page of images asks for no attachment.
    def animated? = state == "ready" && details.to_h["animated"] == true

    def animation_left_out? = state == "ready" && !animated? && details.to_h["frame_count"].to_i > 1

    Moving = Data.define(:frames, :cleaned) do
      def details = { "frame_count" => frames, "animated" => !cleaned.nil? }
    end

    private

    # Children and cropped images are never drawn moving.
    def moving_copy(source)
      return if parent_id || holder&.stored_file_cropped?(self)

      frames = AnimationCleaning.frames_in(source)
      Moving.new(frames:, cleaned: cleaned_animation(source)) if frames > 1
    end

    def cleaned_animation(source)
      cleaned = AnimationCleaning.clean(source, pixels: workspace_limit(:image, :pixels), longest_side: DOCUMENT_SIZE)
      cleaned if cleaned.size <= limit_for(:size)
    rescue Cleaning::Refused
      nil
    rescue StandardError => error
      Rails.error.report(error, handled: true, severity: :warning, context: { stored_file_id: id }, source: "stored_file.animation")
      nil
    end

    # The earlier one goes after the commit, so a rolled-back run keeps it.
    def keep_animation(blob)
      return animation.attach!(blob) if blob
      return unless animation.attached?

      earlier = animation.blob
      animation.detach
      StoredFile.current_transaction.after_commit { earlier.purge_later }
    end
  end
end
