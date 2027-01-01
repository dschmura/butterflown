# frozen_string_literal: true

module UI
  # Text that people can quote in a field on the page, all of it or the part they select.
  # Usage, options and the accessibility contract: docs/components/quote.md in the
  # modelrails_ui gem (`bundle show modelrails_ui`); live examples in Lookbook.
  class QuoteComponent < ApplicationComponent
    ACTIONS = "selectionchange@document->quote#follow keydown.esc@document->quote#hide " \
              "pointerup@document->quote#release pointercancel@document->quote#release"

    # to:     the id of the field the quote goes in: a textarea, or a Trix or Lexxy editor
    # author: who wrote the text. It goes above the quote, and in the button's name
    # label:  the button's text, in place of "Quote"
    def initialize(to:, author: nil, label: nil, **html_attrs)
      raise ArgumentError, "UI::QuoteComponent to: can't be blank. It is the id of the field to quote in." if to.blank?

      @to = to
      @author = author.presence
      @label = label.presence
      @html_attrs = html_attrs.symbolize_keys
      @extra_class = @html_attrs.delete(:class)
    end

    def call
      raise ArgumentError, "UI::QuoteComponent needs a passage to quote. Give it a block." if content.blank?

      content_tag(:div, safe_join([ shortcut, passage, button ]), **merge_html_attrs({ class: cn("relative space-y-2", @extra_class),
        data: add_caller_data(controller: "quote", action: ACTIONS, quote_to_value: @to, quote_intro_value: intro) }, @html_attrs))
    end

    private

    # Takes the caller's data out of the attributes. Their controller and action run beside ours.
    def add_caller_data(**wiring)
      given = @html_attrs.delete(:data).to_h.symbolize_keys
      given.merge(wiring.compact) { |name, theirs, ours| %i[controller action].include?(name) ? "#{ours} #{theirs}" : ours }
    end

    def passage = content_tag(:div, content, data: { quote_target: "passage" })

    def intro
      I18n.t("modelrails_ui.quote.intro", author: @author, default: "%{author} wrote:") if @author
    end

    def button(data: {}, **options)
      render(UI::ButtonComponent.new(text, variant: :outline, tone: :neutral, "aria-label": spoken_name,
        data: { action: "pointerdown->quote#hold blur->quote#forget quote#add" }.merge(data), **options))
    end

    # Beside the selection, for the mouse, and no Tab stop: the keyboard has the other button.
    # Before the passage, because three clicks on a last paragraph select up to the text after it.
    def shortcut
      button(class: "absolute z-10 bg-surface-overlay shadow-md hover:bg-surface-sunken", hidden: true, tabindex: "-1", data: { quote_target: "shortcut" })
    end

    def text = @label || I18n.t("modelrails_ui.quote.button", default: "Quote")

    # It says whose text it is, because a page can have many of these buttons.
    def spoken_name
      I18n.t("modelrails_ui.quote.button_label", author: @author, default: "Quote %{author}") if @author && !@label
    end
  end
end
