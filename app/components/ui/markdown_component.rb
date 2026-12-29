# frozen_string_literal: true

module UI
  # Text that people typed, also people you don't know, shown safely.
  # Usage, options and the accessibility contract: docs/components/markdown.md in the
  # modelrails_ui gem (`bundle show modelrails_ui`); live examples in Lookbook.
  class MarkdownComponent < ApplicationComponent
    BASE = "space-y-4 break-words text-text-body"

    # Typed HTML is escaped, so it shows as text.
    COMMONMARK = {
      render: { unsafe: false, escape: true, hardbreaks: true, github_pre_lang: true, full_info_string: true, escaped_char_spans: false },
      extension: {
        strikethrough: true, table: true, autolink: true, tasklist: true, header_ids: nil, shortcodes: false, tagfilter: false
      }
    }.freeze

    # Every element that can come out, with its classes. The others leave only their text.
    ELEMENTS = {
      "p" => nil, "br" => nil, "em" => nil, "del" => nil,
      # Each item reads in its own direction, while its bullet stays with the others.
      "li" => "[unicode-bidi:plaintext]",
      "strong" => "font-semibold text-text-heading",
      "code" => "rounded bg-surface-sunken px-1 font-mono text-text-heading",
      "hr" => "border-border-strong",
      "thead" => nil, "tbody" => nil, "tr" => nil
    }.freeze

    RTL = /[\p{Hebrew}\p{Arabic}\p{Syriac}\p{Thaana}\p{Nko}\p{Samaritan}\p{Mandaic}\p{Adlam}\p{Hanifi_Rohingya}]/

    LEVELS = [ 1, 2, 3, 4, 5, 6 ].freeze

    # From the top heading of the text to the deeper ones.
    HEADING_SIZES = %w[text-xl text-lg text-base].freeze

    # Quotes and lists inside each other. Deeper ones take no more room, or the page would scroll sideways.
    INDENTED_LEVELS = 4
    QUOTE_INDENT = "border-s-4 border-border-strong ps-4"
    TASK_INDENT = "ps-6 [&>li>svg]:-ms-6"
    # By the digits of the last number. A longer one stands inside, or it would be cut on the left.
    NUMBER_INDENTS = { 1 => "ps-6", 2 => "ps-8" }.freeze
    MARKER_INSIDE = "list-inside [&>li>p:first-child]:inline"

    BOX = "M5 3h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2Z"
    CHECK = "M8 12l3 3 5-6"

    CELL = "border-b border-border px-3 py-2 align-top"
    HEADER_CELL = "border-b border-border-strong px-3 py-2 align-bottom font-semibold text-text-heading"
    ALIGNMENTS = { "left" => "text-start", "center" => "text-center", "right" => "text-end" }.freeze

    # text-interactive is under 7:1 on a sunken surface.
    LINK = "rounded-sm text-interactive-hover underline underline-offset-4 focus-ring"
    SCHEMES = %w[http https mailto].freeze

    # The languages an author can name. Only the name on the left reaches the page.
    LANGUAGES = {
      "bash" => %w[bash sh shell zsh], "c" => %w[c], "cpp" => %w[cpp c++], "csharp" => %w[csharp cs c#], "css" => %w[css],
      "diff" => %w[diff patch], "dockerfile" => %w[dockerfile docker], "erb" => %w[erb], "go" => %w[go golang],
      "html" => %w[html], "java" => %w[java], "javascript" => %w[javascript js], "json" => %w[json], "jsx" => %w[jsx],
      "kotlin" => %w[kotlin kt], "php" => %w[php], "python" => %w[python py], "ruby" => %w[ruby rb], "rust" => %w[rust rs],
      "scss" => %w[scss], "sql" => %w[sql], "swift" => %w[swift], "toml" => %w[toml], "tsx" => %w[tsx],
      "typescript" => %w[typescript ts], "xml" => %w[xml], "yaml" => %w[yaml yml]
    }.flat_map { |name, spellings| spellings.map { |spelling| [ spelling, name ] } }.to_h.freeze

    # What shows nothing: spaces, control characters, the blank Braille and Hangul letters, and what fonts ignore.
    BLANK = /[[:space:][:cntrl:]\p{Default_Ignorable_Code_Point}\u2800\uFFF9-\uFFFB]/

    # For the whole text, because coloring twice the code can take four times as long.
    COLORED_CODE = 5_000

    # A text over one of these shows as it was typed. The docs name them.
    MAX_LENGTH = 100_000
    MAX_DEPTH = 100
    MAX_BLOCKS = 200
    MAX_CELLS = 5_000
    # Longest row times lines: a short text can ask for a table of millions of cells.
    MAX_ASKED_CELLS = 100_000

    # level: the heading level the top heading of the text gets
    def initialize(text:, level: 2, **html_attrs)
      raise ArgumentError, "UI::MarkdownComponent level: must be 1 to 6, got #{level.inspect}" unless LEVELS.include?(level)

      @text = plain_utf8(text).gsub(/\r\n?/, "\n")
      @level = level
      @html_attrs = html_attrs.symbolize_keys
      @extra_class = @html_attrs.delete(:class)
    end

    def render? = @text.present?

    def call
      content_tag(:div, readable(formatted) || as_typed(@text), **merge_html_attrs({ class: cn(BASE, @extra_class) }, @html_attrs))
    end

    private

    # A new String, because one marked html_safe would not be escaped.
    def plain_utf8(text)
      plain = String.new(text.to_s)
      plain.force_encoding(Encoding::UTF_8) if plain.encoding == Encoding::BINARY
      plain.encode(Encoding::UTF_8, invalid: :replace, undef: :replace).scrub
    rescue Encoding::ConverterNotFoundError
      plain.force_encoding(Encoding::UTF_8).scrub
    end

    def formatted
      parsed&.then { |page| rebuilt_children(page) }
    end

    def readable(html) = (html unless html.nil? || nothing_to_read?(html))

    # nil without CommonMarker 1.1 or newer, and for a text over the limits.
    def parsed
      return if @text.size > MAX_LENGTH || asked_cells > MAX_ASKED_CELLS

      require "commonmarker"
      html = ::Commonmarker.to_html(@text, options: COMMONMARK, plugins: { syntax_highlighter: nil })
      page = Nokogiri::HTML5.fragment(html, max_tree_depth: MAX_DEPTH)
      return if page.css("pre, table").size > MAX_BLOCKS || page.css("td, th").size > MAX_CELLS

      page.xpath(".//*[local-name()='script' or local-name()='style'] | .//comment()").remove
      page
    rescue LoadError, StandardError
      nil
    end

    def asked_cells
      lines = @text.lines
      lines.map { |line| line.count("|") + 1 }.max * lines.size
    end

    # The safety rule: a new element from our own list, never the parsed one or its attributes.
    def rebuilt(node)
      return typed_html?(node) ? as_typed(node.text) : node.text unless node.element?

      name = node.name
      return link(node) if name == "a"
      return code_block(node) if name == "pre"
      return task_box(node) if name == "input"
      return quote(node) if name == "blockquote"
      return list(node) if name.in?(%w[ul ol])
      return table(node) if name == "table"
      return cell(node) if name.in?(%w[th td])
      return heading(node) if name.match?(/\Ah[1-6]\z/)
      # Never loaded: a remote image tells its owner who reads the page and when.
      return node["alt"].to_s if name == "img"
      return rebuilt_children(node) unless ELEMENTS.key?(name)
      return tag.public_send(name, class: ELEMENTS[name]) if name.in?(%w[br hr])

      content_tag(name, rebuilt_children(node), class: ELEMENTS[name], dir: ("auto" if name == "p"))
    end

    # Escaped HTML stands bare where a paragraph would be, with its line breaks as they were typed.
    def typed_html?(node)
      parent = node.parent.name
      parent.in?(%w[#document-fragment blockquote]) || (parent == "li" && node.text.strip.include?("\n"))
    end

    def rebuilt_children(node) = safe_join(node.children.map { |child| rebuilt(child) })

    def link(node)
      text = rebuilt_children(node)
      address = node["href"].to_s.gsub(/\p{C}/, "").strip
      return text unless [ address, CGI.unescape(address).scrub ].all? { |spelling| harmless?(spelling) }

      outside = address[/\A[^\/?#]*:/]
      text = outside ? address : (return) if nothing_to_read?(text)
      # A pointer that rests on a stranger's link must not make Turbo ask our site for it.
      content_tag(:a, text, href: address, class: LINK, data: { turbo_prefetch: "false" },
        rel: ("nofollow ugc noopener" if outside&.match?(/\Ahttps?:/i)))
    end

    # A browser reads \ as /, and //host leaves the site while it looks like a path of ours.
    def harmless?(address)
      plain = address.gsub(/[[:space:]\p{C}]/, "").tr("\\", "/")
      scheme = plain[/\A([^\/?#]*):/, 1]
      plain.present? && !plain.start_with?("//") && (scheme.nil? || SCHEMES.include?(scheme.downcase))
    end

    # One level below the heading it belongs to, whatever levels the author skipped.
    def heading(node)
      text = rebuilt_children(node)
      return if nothing_to_read?(text)

      typed_level = node.name[1].to_i
      @open_headings = (@open_headings || []).take_while { |level| level < typed_level }.push(typed_level)
      depth = @open_headings.size - 1
      size = HEADING_SIZES[depth] || HEADING_SIZES.last
      content_tag(:"h#{[ @level + depth, 6 ].min}", text, dir: "auto", class: "font-semibold text-text-heading #{size}")
    end

    def code_block(node)
      code = node.text.chomp
      return words_after_fence(node) if code.blank?

      @colored = @colored.to_i + code.size
      render(UI::CodeBlockComponent.new(code: code, language: (language_of(node) if @colored <= COLORED_CODE)))
    end

    # Somebody who writes on the line of the backticks and never closes them has typed words, not code.
    def words_after_fence(node)
      words = [ node["lang"], node["data-meta"] ].compact.join(" ")
      as_typed("```#{words}") if words.present?
    end

    # CommonMarker writes the language on the pre, or on the code inside it.
    def language_of(node)
      typed = node["lang"] || node.at_css("code[class]").to_h["class"].to_s[/\Alanguage-(.+)/, 1]
      LANGUAGES[typed.to_s[/\A[^\s,{]+/]&.downcase]
    end

    def quote(node)
      text, indented = nested(node)
      content_tag(:blockquote, text, dir: direction(node), class: cn("space-y-4", (QUOTE_INDENT if indented)))
    end

    def list(node)
      items, indented = nested(node)
      return task_list(node, items, indented) if node.at_xpath("./li/input[@type='checkbox']")

      numbered = node.name == "ol"
      first = first_number(node) if numbered
      last = (first || 1).to_i + node.element_children.size - 1
      room = NUMBER_INDENTS[numbered ? last.to_s.size : 1] if indented
      content_tag(node.name, items, start: first, dir: direction(node), class: "#{numbered ? "list-decimal" : "list-disc"} space-y-1 #{room || MARKER_INSIDE}")
    end

    # role: Safari drops the list role from a list without markers.
    def task_list(node, items, indented)
      content_tag(node.name, items, dir: direction(node), role: "list", class: cn("list-none space-y-1 [&>li>svg+p]:inline", (TASK_INDENT if indented)))
    end

    # From the first letter. dir="auto" on a list or a quote would skip the blocks inside that have their own.
    def direction(node)
      letter = node.text[/\p{L}/]
      letter && (letter.match?(RTL) ? "rtl" : "ltr")
    end

    # What is in it, and whether there is room to indent it.
    def nested(node)
      @nesting = @nesting.to_i + 1
      [ rebuilt_children(node), @nesting <= INDENTED_LEVELS ]
    ensure
      @nesting -= 1
    end

    # A picture: a disabled checkbox is too pale to read in most browsers.
    def task_box(node)
      return unless node["type"] == "checkbox"

      done = node.key?("checked")
      name = done ? I18n.t("modelrails_ui.markdown.done", default: "Done") : I18n.t("modelrails_ui.markdown.not_done", default: "Not done")
      content_tag(:svg, tag.path(d: done ? "#{BOX}#{CHECK}" : BOX),
        role: "img", "aria-label": name, viewBox: "0 0 24 24", fill: "none", stroke: "currentColor",
        "stroke-width": "2", "stroke-linecap": "round", "stroke-linejoin": "round",
        class: "me-1 inline size-4 shrink-0 align-[-0.125em]")
    end

    # A group, because a text with ten tables would have ten landmarks with the same name.
    def table(node)
      name = I18n.t("modelrails_ui.markdown.table", default: "Table")
      render(UI::ScrollAreaComponent.new(orientation: :horizontal, max_h: nil, role: "group", aria_label: name)) do
        content_tag(:table, rebuilt_children(node), dir: direction(node), class: "min-w-full border-collapse text-sm")
      end
    end

    # A header without words is a plain cell, or a screen reader finds a header with no name.
    def cell(node)
      text = rebuilt_children(node)
      header = node.name == "th" && !nothing_to_read?(text)
      classes = "#{header ? HEADER_CELL : CELL} #{ALIGNMENTS.fetch(node["align"], "text-start")}"
      header ? content_tag(:th, text, scope: "col", dir: "auto", class: classes) : content_tag(:td, text, dir: "auto", class: classes)
    end

    def nothing_to_read?(html) = html.to_str.gsub(/<[^>]*>/, "").match?(/\A#{BLANK}*\z/o)

    def first_number(list) = list["start"]&.match(/\A\d{1,9}\z/)&.to_s

    # Escaped paragraphs with their line breaks.
    def as_typed(text)
      paragraphs = text.lines(chomp: true).slice_when { |one, two| one.blank? != two.blank? }
      safe_join(paragraphs.reject { |lines| lines.first.blank? }.map { |lines| content_tag(:p, safe_join(lines, tag.br), dir: "auto") })
    end
  end
end
