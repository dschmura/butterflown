# frozen_string_literal: true

module UI
  # An underlined text link to another page, inside a sentence or on its own.
  # Usage, options and the accessibility contract: docs/components/link.md in the
  # modelrails_ui gem (`bundle show modelrails_ui`); live examples in Lookbook.
  class LinkComponent < ApplicationComponent
    # No 44px box: it would break the line spacing of the sentence around it.
    BASE = "rounded-sm text-interactive underline underline-offset-4 transition-colors " \
           "hover:text-interactive-hover focus-ring"

    # A box with an arrow leaving it.
    ICON = "M15 3h6v6M10 14 21 3M18 13v6a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2h6"

    def initialize(text = nil, href:, external: false, current: false, **html_attrs)
      raise ArgumentError, "UI::LinkComponent href: can't be nil" if href.nil?

      @text = text
      @href = href
      @external = external
      @current = current
      @html_attrs = html_attrs.symbolize_keys
      @extra_class = @html_attrs.delete(:class)
    end

    def call
      text = content.presence || @text
      raise ArgumentError, "UI::LinkComponent needs text: pass it first or as a block" if text.blank?

      text = safe_join([ trim_end(text), new_tab_icon, new_tab_text ]) if @external
      content_tag(:a, text, **link_attrs)
    end

    private

    # target, rel and aria-current go last, so a caller can't contradict external: or current:.
    def link_attrs
      attrs = merge_html_attrs({ href: @href, class: cn(BASE, @extra_class) }, @html_attrs)
      attrs.merge!(target: "_blank", rel: rel_with_noopener(attrs[:rel])) if @external
      attrs[:"aria-current"] = "page" if @current
      attrs
    end

    def rel_with_noopener(rel)
      (Array(rel).join(" ").split | [ "noopener" ]).join(" ")
    end

    # A trailing space would let the icon wrap onto a line of its own.
    def trim_end(text)
      trimmed = text.to_s.rstrip
      text.html_safe? ? trimmed.html_safe : trimmed
    end

    # The word joiner (U+2060) keeps the icon on the same line as the last word.
    def new_tab_icon
      svg = content_tag(:svg,
        content_tag(:path, nil, d: ICON, "stroke-linecap": "round", "stroke-linejoin": "round"),
        class: "ml-1 inline size-[0.875em] align-baseline", viewBox: "0 0 24 24", fill: "none",
        stroke: "currentColor", "stroke-width": "2")
      content_tag(:span, safe_join([ "\u2060", svg ]), class: "whitespace-nowrap", "aria-hidden": "true")
    end

    def new_tab_text
      label = I18n.t("modelrails_ui.link.new_tab", default: "(opens in a new tab)")
      content_tag(:span, " #{label}", class: "sr-only")
    end
  end
end
