# Rich text read until it reads back as it is written. Malformed HTML can name a file only on its second read or later,
# and Action Text reads a body afresh on each save and view, so what is checked is what stays.
module SettledRichText
  READS = 10
  # A parser drops one line break after each of these tags on every read.
  LEADING_BREAK_DROPPED = "pre, textarea, listing"

  class Unsettled < StandardError; end

  def self.of(html)
    READS.times do
      fragment = ActionText::Content.new(html).fragment
      fragment.find_all(LEADING_BREAK_DROPPED).each { |node| node.child.content = node.child.content.sub(/\A\n+/, "") if node.child&.text? }
      read = ActionText::HtmlConversion.node_to_html(fragment.source)
      return fragment if read == html

      html = read
    end
    raise Unsettled, "still changing after #{READS} reads"
  end
end
