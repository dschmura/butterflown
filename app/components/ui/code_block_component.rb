# frozen_string_literal: true

module UI
  # Some code, shown as it was written, that people can read, scroll and copy.
  # Usage, options and the accessibility contract: docs/components/code_block.md in the
  # modelrails_ui gem (`bundle show modelrails_ui`); live examples in Lookbook.
  class CodeBlockComponent < ApplicationComponent
    BASE = "rounded-lg border border-border bg-surface-raised text-sm"
    HEADER = "flex flex-wrap items-center justify-end gap-x-4 gap-y-1 border-b border-border px-4 py-2"
    TITLE = "min-w-0 grow break-words font-medium text-text-heading"
    # The focus outline is drawn inside, where the block's rounded edge can't cut it off.
    SCROLL = "bg-surface-sunken focus-visible:-outline-offset-2 first:rounded-t-[inherit] last:rounded-b-[inherit]"
    CODE = "min-w-full w-max px-4 py-3 font-mono text-text-heading"

    # Rouge's kinds of word, the exact ones first. Bold and italic help where colors are taken away.
    STYLES = {
      "Comment" => "italic text-text-muted",
      "Keyword" => "font-semibold text-interactive-hover",
      "Operator.Word" => "font-semibold text-interactive-hover",
      "Name.Tag" => "font-semibold text-interactive-hover",
      "Literal.String" => "text-success",
      "Literal" => "text-accent-hover",
      "Generic.Inserted" => "text-success",
      "Generic.Deleted" => "text-danger"
    }.freeze

    # Some of Rouge's languages take four times as long for twice the code.
    HIGHLIGHT_LIMIT = 20_000

    # The lexer for a language, or nil without the Rouge gem or for a language it doesn't know.
    def self.lexer(language)
      require "rouge"
      ::Rouge::Lexer.find(language.downcase)
    rescue LoadError
      nil
    end

    # The icons `copy` uses, because the same controller swaps them.
    CLIPBOARD = "M9 2h6a1 1 0 0 1 1 1v2a1 1 0 0 1-1 1H9a1 1 0 0 1-1-1V3a1 1 0 0 1 1-1Z " \
                "M16 4h2a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2h2"
    CHECK = "M20 6 9 17l-5-5"

    # language: such as "ruby"; shown above the code when there is no title
    # copyable: adds a button that copies the code
    def initialize(code:, language: nil, title: nil, copyable: true, **html_attrs)
      raise ArgumentError, "UI::CodeBlockComponent code: can't be nil. Pass \"\" to show an empty block." if code.nil?

      @code = plain_utf8(code)
      @language = plain_utf8(language).strip.presence
      @title = plain_utf8(title).presence
      @copyable = copyable && @code.present?
      @html_attrs = html_attrs.symbolize_keys
      @extra_class = @html_attrs.delete(:class)
    end

    def call
      content_tag(:div, **merge_html_attrs({ class: cn(BASE, @extra_class) }, @html_attrs)) do
        safe_join([ header, scroll_region ].compact)
      end
    end

    private

    # A new String, because one marked html_safe would not be escaped.
    def plain_utf8(value)
      text = String.new(value.to_s)
      text.force_encoding(Encoding::UTF_8) if text.encoding == Encoding::BINARY
      text.encode(Encoding::UTF_8, invalid: :replace, undef: :replace).scrub
    rescue Encoding::ConverterNotFoundError
      text.force_encoding(Encoding::UTF_8).scrub
    end

    def header
      return unless caption || @copyable

      title = content_tag(:div, caption, class: TITLE, data: { slot: "code-block-title" }) if caption
      content_tag(:div, class: HEADER, data: (copy_wiring if @copyable)) do
        safe_join([ title, *(copy_parts if @copyable) ].compact)
      end
    end

    def caption = @title || @language

    # A group, because a page with ten examples would have ten landmarks named "ruby".
    def scroll_region
      render(UI::ScrollAreaComponent.new(
        orientation: :horizontal, max_h: nil, class: SCROLL, role: "group", dir: "ltr",
        aria_label: caption || I18n.t("modelrails_ui.code_block.label", default: "Code")
      )) { content_tag(:pre, content_tag(:code, highlighted), class: CODE) }
    end

    # Our own spans, because Rouge's formatter can be told not to escape. Rouge's text is used only
    # when it is the same as ours, and a lexer that fails must not break the page.
    def highlighted
      lexer = self.class.lexer(@language) if @language && @code.size <= HIGHLIGHT_LIMIT
      return @code unless lexer

      words = lexer.new.lex(@code).map { |token, text| [ style_for(token.qualname), text ] }
      return @code unless words.map(&:last).join == @code

      safe_join(words.chunk_while { |one, two| one.first == two.first }.map { |group| styled(group) })
    rescue StandardError
      @code
    end

    def style_for(name)
      STYLES.find { |kind, _style| name == kind || name.start_with?("#{kind}.") }&.last
    end

    def styled(words)
      text = words.map(&:last).join
      style = words.first.first
      style ? content_tag(:span, text, class: style) : text
    end

    def copy_wiring
      { controller: "copy", state: "idle",
        copy_copied_value: I18n.t("modelrails_ui.copy.copied", label: copied_name, default: "Copied %{label} to the clipboard"),
        copy_failed_value: I18n.t("modelrails_ui.code_block.copy_failed", label: copied_name,
          default: "Couldn't copy %{label}. Select it, then use your browser or device copy command.") }
    end

    def copied_name = @title || I18n.t("modelrails_ui.code_block.noun", default: "code")

    def copy_parts = [ copy_source, copy_messages, copy_button ]

    # Not a text field, which would change the line breaks. HTML turns a bare carriage return
    # into a line feed, so that one is written as an entity.
    def copy_source
      value = safe_join(@code.split("\r", -1), "&#13;".html_safe)
      tag.input(type: "hidden", value: value, autocomplete: "off", data: { copy_target: "source" })
    end

    # Here and empty from the start, because a screen reader announces only what changes in them.
    def copy_messages
      content_tag(:div, class: "text-xs") do
        safe_join([
          content_tag(:p, nil, role: "status", class: "text-text-body", data: { copy_target: "status" }),
          content_tag(:p, nil, role: "alert", class: "text-text-body", data: { copy_target: "error" })
        ])
      end
    end

    def copy_button
      action = I18n.t("modelrails_ui.copy.action", default: "Copy")
      label = I18n.t("modelrails_ui.copy.button_label", action: action, label: copied_name, default: "%{action} %{label}")
      render(UI::ButtonComponent.new(variant: :outline, tone: :neutral, class: "gap-2", "aria-label": label, data: { action: "copy#copy" })) do
        safe_join([ icon(CLIPBOARD, target: "copyIcon"), icon(CHECK, target: "successIcon", hidden: true), content_tag(:span, action) ])
      end
    end

    def icon(path, target:, hidden: false)
      content_tag(:svg, tag.path(d: path),
        xmlns: "http://www.w3.org/2000/svg", viewBox: "0 0 24 24", fill: "none",
        stroke: "currentColor", "stroke-width": "2", "stroke-linecap": "round", "stroke-linejoin": "round",
        "aria-hidden": "true", focusable: "false", hidden: hidden, class: "size-4 shrink-0", data: { copy_target: target })
    end
  end
end
