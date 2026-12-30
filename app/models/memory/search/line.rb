class Memory
  class Search
    # One thing a search reads of a memory: its words, what others remember, a photo's or a tag. `part_id` is the part
    # it is on, for one that is on a part.
    Line = Data.define(:from, :text, :part_id) do
      def initialize(from:, text:, part_id: nil) = super

      def matches?(wanted) = Search.plain(text).include?(wanted)

      # What was searched for as it is written here, with what stands either side of it, cut to about `length`.
      def around(query, length: 160)
        written = text.squish
        found = place_of(Search.plain(query), written)
        return Excerpt.new(before: written.truncate(length, separator: " "), match: "", after: "") unless found

        from = first_word_from(written, found.begin - ((length - found.size) / 2), found.begin)
        upto = [ from + length, found.end ].max
        after = written[found.end..].truncate([ upto - found.end, 1 ].max, separator: " ", omission: "…")
        Excerpt.new(before: "#{"…" if from.positive?}#{written[from...found.begin]}", match: written[found], after: after)
      end

      private

      # Matching drops accents and case, so the place is found letter by letter and told in the letters as written.
      def place_of(wanted, written)
        plain, origins = +"", []
        written.each_char.with_index do |letter, index|
          simple = letter.ascii_only? ? letter.downcase : letter.unicode_normalize(:nfkd).gsub(/\p{Mn}/, "").downcase
          plain << simple
          simple.length.times { origins << index }
        end
        return unless wanted.present? && (at = plain.index(wanted))

        origins[at]...[ origins[at + wanted.length] || written.length, origins[at + wanted.length - 1] + 1 ].max
      end

      def first_word_from(written, near, found_at)
        return 0 unless near.positive?

        space = written.index(" ", near)
        space && space < found_at ? space + 1 : found_at
      end
    end

    Excerpt = Data.define(:before, :match, :after)
  end
end
