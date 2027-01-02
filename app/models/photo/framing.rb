class Photo < ApplicationRecord
  # A photo turned by quarters, then cut to a part of itself, kept as its turn and that part's left, top, width and
  # height in ten-thousandths of the turned photo. Its file never changes. See /docs/developer/memories.
  class Framing
    class CannotBeMade < StandardError; end

    WHOLE = 10_000
    SMALLEST = 500
    ALL_OF_IT = "0 0 0 10000 10000".freeze
    TURNS = [ 0, 90, 180, 270 ].freeze
    KEPT_AS = /\A(\d{1,3}) (\d{1,5}) (\d{1,5}) (\d{1,5}) (\d{1,5})\z/

    attr_reader :turn

    # Nil for a photo shown as it is.
    def self.parse(text)
      numbers = KEPT_AS.match(text.to_s)&.captures&.map(&:to_i) or return
      framing = new(*numbers)
      framing if framing.possible? && !framing.changes_nothing?
    end

    def self.valid?(text)
      text.blank? || KEPT_AS.match(text.to_s).then { |kept| kept.present? && new(*kept.captures.map(&:to_i)).possible? }
    end

    def initialize(turn, left, top, width, height)
      @turn, @left, @top, @width, @height = turn, left, top, width, height
    end

    def possible?
      TURNS.include?(turn) && [ @width, @height ].min >= SMALLEST && [ @left + @width, @top + @height ].max <= WHOLE
    end

    def changes_nothing? = turn.zero? && !cropped?

    def to_s = [ turn, @left, @top, @width, @height ].join(" ")

    # What a variant is asked for, from the size of the photo's file.
    def cuts(width:, height:)
      across, down = (turn % 180).zero? ? [ width, height ] : [ height, width ]
      { rotate: (turn if turn.positive?), crop: ([ *part_of(across, @left, @width), *part_of(down, @top, @height) ].values_at(0, 2, 1, 3) if cropped?) }.compact
    end

    # Made the first time it is asked for, then kept. Never the whole photo instead: that may hold what was cut out.
    def copy_of(image, **smaller)
      width, height = size_of(image)
      raise CannotBeMade, "the photo gives no size" unless width && height

      image.variant(**cuts(width:, height:), **smaller, saver: { strip: true }).processed.download
    rescue *SmallCopy::FAILURES.filter_map(&:safe_constantize) => error
      raise CannotBeMade, error.message
    end

    private

    def size_of(image)
      image.blob.analyze unless image.blob.metadata.values_at("width", "height").all?
      image.blob.metadata.values_at("width", "height")
    end

    def cropped? = [ @width, @height ] != [ WHOLE, WHOLE ]

    def part_of(side, from, share)
      start = [ from * side / WHOLE, side - 1 ].min
      [ start, (share * side / WHOLE.to_f).round.clamp(1, side - start) ]
    end
  end
end
