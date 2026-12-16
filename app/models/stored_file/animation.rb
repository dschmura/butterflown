class StoredFile < ApplicationRecord
  # An animated image's moving copy, beside the still every page draws until a reader plays it.
  # One that cannot be made never fails its image. See /docs/developer/stored-files.
  module Animation
    extend ActiveSupport::Concern

    # What processing records: how many frames the upload had, and whether its moving copy was kept.
    DETAILS = %w[frame_count animated].freeze

    included do
      has_one_attached :animation
      validates :animation, content_type: [ AnimationCleaning::CONTENT_TYPE ], size: { less_than_or_equal_to: -> { StoredFiles.largest_size } }
    end

    # Read from the details, so a page of images asks for no attachment.
    def animated? = state == "ready" && details.to_h["animated"] == true

    # An animation readers see only the first frame of, since its moving copy could not be kept.
    def animation_left_out? = state == "ready" && !animated? && details.to_h["frame_count"].to_i > 1

    # What processing found: the frame count, and the moving copy unless it could not be kept.
    Moving = Data.define(:frames, :cleaned) do
      def details = { "frame_count" => frames, "animated" => !cleaned.nil? }
    end

    private

    # Nil for a still, for a poster or other child, and for an image its holder crops, none of which is drawn moving.
    def moving_copy(source)
      return if parent_id || holder&.stored_file_cropped?(self)

      frames = AnimationCleaning.frames_in(source)
      Moving.new(frames:, cleaned: cleaned_animation(source)) if frames > 1
    end

    # A refusal is an answer, such as too many pixels; anything else is reported, and the still is kept either way.
    def cleaned_animation(source)
      cleaned = AnimationCleaning.clean(source, pixels: workspace_limit(:image, :pixels), longest_side: DOCUMENT_SIZE)
      cleaned if cleaned.size <= limit_for(:size)
    rescue Cleaning::Refused
      nil
    rescue StandardError => error
      Rails.error.report(error, handled: true, severity: :warning, context: { stored_file_id: id }, source: "stored_file.animation")
      nil
    end

    # In the transaction that wins the row. A file cleaned again may have none now, so the earlier one goes once that commits.
    def keep_animation(blob)
      return animation.attach!(blob) if blob
      return unless animation.attached?

      earlier = animation.blob
      animation.detach
      StoredFile.current_transaction.after_commit { earlier.purge_later }
    end
  end
end
