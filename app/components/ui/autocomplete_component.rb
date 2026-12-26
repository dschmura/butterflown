# frozen_string_literal: true

require "digest"

module UI
  # A text field that suggests answers and accepts any text.
  # Usage, options and the accessibility contract: docs/components/autocomplete.md in the
  # modelrails_ui gem (`bundle show modelrails_ui`); live examples in Lookbook.
  class AutocompleteComponent < ApplicationComponent
    # Placed like the list of `combobox`: against the field, and in the top layer.
    LIST = "z-50 mt-1 max-h-60 overflow-y-auto rounded-md border border-border-strong bg-surface-overlay p-1 shadow-md " \
           "supports-[position-area:bottom]:fixed supports-[position-area:bottom]:[position-area:bottom_span-right] " \
           "supports-[position-area:bottom]:[width:anchor-size(width)] " \
           "supports-[position-area:bottom]:[position-try-fallbacks:flip-block] " \
           "not-supports-[position-area:bottom]:absolute not-supports-[position-area:bottom]:top-full " \
           "not-supports-[position-area:bottom]:left-0 not-supports-[position-area:bottom]:w-full"
    # The highlight has an outline too, because forced colors drop the background.
    OPTION = "flex min-h-input cursor-pointer select-none items-center rounded-sm px-3 py-2 text-sm text-text-body " \
             "hover:bg-surface-sunken hover:text-text-heading " \
             "aria-selected:bg-surface-sunken aria-selected:text-text-heading " \
             "aria-selected:outline-2 aria-selected:-outline-offset-2 aria-selected:outline-interactive-focus"

    # options:      the suggestions, as plain text
    # label_hidden: names the field with aria-label, for a page that already shows the label
    # html_attrs:   go to the input, with required:, invalid: and describedby: as in UI::InputComponent
    def initialize(name:, options:, label:, value: nil, label_hidden: false, **html_attrs)
      raise ArgumentError, "UI::AutocompleteComponent name: can't be blank. Pass the field's name, such as \"trip[city]\"." if name.blank?
      raise ArgumentError, "UI::AutocompleteComponent label: can't be blank. It names the field." if label.blank?

      @name = name
      @options = Array(options).each { |option| check_option(option) }.map(&:to_s).compact_blank.uniq
      @label = label
      @value = value
      @label_hidden = label_hidden
      @html_attrs = html_attrs.symbolize_keys
      @html_attrs.delete(:type)
      @id = @html_attrs.delete(:id).presence || name.to_s.gsub(/[^[:alnum:]]+/, "_").gsub(/\A_+|_+\z/, "")
    end

    def call
      content_tag(:div, class: "space-y-1", data: { slot: "control" }) do
        safe_join([ label_tag, field ].compact)
      end
    end

    private

    def check_option(option)
      return unless option.is_a?(Hash) || option.is_a?(Array)

      raise ArgumentError, "UI::AutocompleteComponent options: takes plain text, not #{option.inspect}. " \
        "The form sends the text in the field. Use `ui :combobox` to send a value behind a label."
    end

    def label_tag
      return if @label_hidden

      render(UI::LabelComponent.new(@label, for: @id, required: @html_attrs[:required], data: { slot: "label" }))
    end

    def field
      content_tag(:div, safe_join([ input, list, status ]), class: "relative", style: "anchor-name: --#{@id}",
        data: { controller: "autocomplete",
                action: "input->autocomplete#suggest change->autocomplete#skipRepeat:capture " \
                        "keydown->autocomplete#navigate focusout->autocomplete#close" })
    end

    def input
      attrs = { id: @id, name: @name, value: @value, autocomplete: "off", role: "combobox",
                "aria-expanded": "false", "aria-controls": list_id, "aria-autocomplete": "list",
                data: { autocomplete_target: "input" } }
      attrs[:"aria-label"] = @label if @label_hidden
      render(UI::InputComponent.new(type: "text", **merge_html_attrs(attrs, @html_attrs)))
    end

    def list_id = "#{@id}-list"

    def list
      content_tag(:div, safe_join(@options.map { |option| suggestion(option) }),
        id: list_id, role: "listbox", "aria-label": @label, hidden: true, class: LIST, style: "position-anchor: --#{@id}",
        data: { autocomplete_target: "list", action: "mousedown->autocomplete#keepFocus click->autocomplete#pick" })
    end

    # The id comes from the text, so a page refresh finds the same suggestion in another place.
    def suggestion(text)
      content_tag(:div, text, id: "#{list_id}-#{Digest::SHA256.hexdigest(text).first(10)}", role: "option",
        "aria-selected": "false", class: OPTION, data: { autocomplete_target: "option" })
    end

    # Here and empty from the start, because a screen reader announces only what changes in it.
    def status
      content_tag(:div, nil, role: "status", class: "sr-only", data: {
        autocomplete_target: "status",
        one: I18n.t("modelrails_ui.autocomplete.results_one", default: "1 suggestion available."),
        other: I18n.t("modelrails_ui.autocomplete.results_other", default: "%{count} suggestions available."),
        empty: I18n.t("modelrails_ui.autocomplete.empty", default: "No suggestions.")
      })
    end
  end
end
