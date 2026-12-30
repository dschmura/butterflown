# frozen_string_literal: true

module UI
  # One control with text, an icon or a button attached to its start or end, drawn as a single field.
  # Usage, options and the accessibility contract: docs/components/input_group.md in the
  # modelrails_ui gem (`bundle show modelrails_ui`); live examples in Lookbook.
  class InputGroupComponent < ApplicationComponent
    # The outline follows the control only: a button in a slot shows its own.
    BASE = "flex w-full items-stretch rounded-md border " \
           "has-[[data-slot=input-group-control]_:focus-visible]:outline " \
           "has-[[data-slot=input-group-control]_:focus-visible]:outline-2 " \
           "has-[[data-slot=input-group-control]_:focus-visible]:outline-offset-2 " \
           "has-[[data-slot=input-group-control]_:focus-visible]:outline-interactive-focus"

    NORMAL = "border-border-control bg-surface-raised text-text-heading"
    ERROR = "border-2 border-danger bg-danger-surface text-danger"
    # The border and fill fade as input's do. The added text keeps its contrast; the control fades itself.
    DISABLED = "cursor-not-allowed border-border-control/50 bg-surface-raised/50 forced-colors:border-[GrayText]"

    # The control's own state, for one marked invalid by hand or disabled by a fieldset.
    CONTROL_ERROR = "has-[[aria-invalid=true]]:border-2 has-[[aria-invalid=true]]:border-danger " \
                    "has-[[aria-invalid=true]]:bg-danger-surface has-[[aria-invalid=true]]:text-danger"
    CONTROL_DISABLED = "has-[[data-slot=input-group-control]>:disabled]:cursor-not-allowed " \
                       "has-[[data-slot=input-group-control]>:disabled]:border-border-control/50 " \
                       "has-[[data-slot=input-group-control]>:disabled]:bg-surface-raised/50 " \
                       "forced-colors:has-[[data-slot=input-group-control]>:disabled]:border-[GrayText]"

    # `!` because the controls draw their error state and focus with stronger selectors.
    CONTROL = "flex min-w-0 flex-1 [&>*]:border-0! [&>*]:bg-transparent! [&>*]:shadow-none! " \
              "[&>*]:outline-none!"

    ADDON = "flex shrink-0 items-center text-sm"
    TEXT_SPACE = { leading: "ps-3", trailing: "pe-3" }.freeze
    INTERACTIVE = "a, button, input, select"
    NAMED = "[aria-label], [aria-labelledby], img[alt]:not([alt='']), title"

    renders_one :leading
    renders_one :trailing

    def initialize(invalid: false, disabled: false, **html_attrs)
      @invalid = invalid
      @disabled = disabled
      @extra_class = html_attrs.delete(:class)
      @html_attrs = html_attrs
    end

    # Spread into the control: `**g.input_attrs(id: "price")`, or `**g.input_attrs(**f.input_attrs)`
    # inside a form_field. Fill the slots first, so their text can be linked.
    def input_attrs(id: nil, describedby: nil, invalid: false, **attrs)
      if id.blank?
        raise ArgumentError, "UI::InputGroupComponent: input_attrs needs the control's id. " \
                             "Pass id: to it, or to the form_field whose input_attrs you spread."
      end

      @control_id = id
      @linked = described_slots
      @invalid ||= invalid
      @disabled ||= attrs[:disabled]
      attrs[:disabled] = true if @disabled
      { id: id, describedby: [ describedby, *@linked.map { |side| addon_id(side) } ].compact_blank.join(" ").presence,
        invalid: @invalid, **attrs }
    end

    def call
      control = content
      ensure_every_text_is_linked

      content_tag(:div, **group_attrs) do
        safe_join([
          addon(:leading, leading),
          content_tag(:div, control, class: CONTROL, data: { slot: "input-group-control" }),
          addon(:trailing, trailing)
        ].compact)
      end
    end

    private

    def group_attrs
      state = [ (@invalid ? ERROR : NORMAL), CONTROL_ERROR, CONTROL_DISABLED, (DISABLED if @disabled) ]
      merge_html_attrs({ class: cn(BASE, state, @extra_class), data: { slot: "control" } }, @html_attrs)
    end

    def addon(side, slot)
      return unless slot

      content_tag(:span, slot, id: (addon_id(side) if @control_id && described_slots.include?(side)),
        class: cn(ADDON, (TEXT_SPACE.fetch(side) unless interactive?(parse(slot)))),
        data: { slot: "input-group-addon" })
    end

    # A button has its own name, and a hidden icon says nothing, so neither describes the control.
    def described_slots
      { leading: leading, trailing: trailing }.compact.select { |side, slot| describes?(side, parse(slot)) }.keys
    end

    def describes?(side, part)
      return says_something?(part) unless interactive?(part)

      # Siblings only: text inside a button's own wrapper, such as a tooltip, belongs to the button.
      return false if part.children.none? { |node| !interactive?(node) && says_something?(node) }

      raise ArgumentError, "UI::InputGroupComponent: the #{side} slot holds text or a button, not both. " \
                           "Put the text in the other slot, or in the form_field's hint."
    end

    def parse(slot)
      Nokogiri::HTML4.fragment(slot.to_s).tap { |part| part.css("[aria-hidden='true']").remove }
    end

    def interactive?(node) = matches_any?(node, INTERACTIVE)

    def says_something?(node) = node.text.present? || matches_any?(node, NAMED)

    # `css` looks below a node only, so an element is also checked itself.
    def matches_any?(node, selector) = node.css(selector).any? || (node.element? && node.matches?(selector))

    def addon_id(side) = "#{@control_id}-#{side}"

    def ensure_every_text_is_linked
      return if @linked.nil? || @linked == described_slots

      raise ArgumentError, "UI::InputGroupComponent: fill the leading and trailing slots before calling " \
                           "input_attrs, or their text is not linked to the control."
    end
  end
end
