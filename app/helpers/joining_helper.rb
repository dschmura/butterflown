module JoiningHelper
  # Someone's own words (a welcome, an invitation's note) as paragraphs of plain text: escaped first, so no
  # tag of theirs becomes a link or an image.
  def plain_paragraphs(text)
    simple_format(h(text), {}, wrapper_tag: "p", sanitize: false)
  end
end
