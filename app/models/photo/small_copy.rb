class Photo < ApplicationRecord
  # A photo's image made smaller for a grid or a list: made the first time it is asked for, kept, and gone when the
  # image goes. Made from the cleaned image alone. See /docs/developer/memories.
  class SmallCopy
    # Sharp across a phone's whole screen, and never cropped.
    LONGEST_SIDE = 1200
    # Making it failed, or its file never arrived: not the photo's fault, which goes out whole instead.
    FAILURES = [ *MemoryResource::Photo::Cleaning::FAILURES, "ActiveStorage::FileNotFoundError" ].freeze

    def initialize(image)
      @image = image
    end

    def download
      @image.variant(resize_to_limit: [ LONGEST_SIDE, LONGEST_SIDE ], saver: { strip: true }).processed.download
    rescue *FAILURES.filter_map(&:safe_constantize) => error
      Rails.error.report(error, handled: true)
      @image.download
    end
  end
end
