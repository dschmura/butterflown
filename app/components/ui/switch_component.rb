# frozen_string_literal: true

module UI
  # A binary on/off toggle backed by a native `<input type="checkbox" role="switch">`.
  # Usage, options and the accessibility contract: docs/components/switch.md in the
  # modelrails_ui gem (`bundle show modelrails_ui`); live examples in Lookbook.
  class SwitchComponent < ApplicationComponent
    ROW = "inline-flex items-center gap-2"
    LABEL = "cursor-pointer has-[:disabled]:cursor-not-allowed"
    TEXT = "text-sm font-medium leading-none"
    TARGET = "inline-flex min-h-input min-w-11 shrink-0 items-center justify-center"
    # The input itself is the 44px target, so a switch without `label:` needs no empty
    # <label> to be clickable: that label would compete with the one naming it (#281).
    INPUT = "peer absolute top-1/2 left-1/2 min-h-input min-w-11 -translate-1/2 " \
            "cursor-pointer appearance-none border-0 bg-transparent bg-none shadow-none " \
            "focus-visible:[outline:2px_solid_transparent] forced-colors:focus-visible:outline-none disabled:cursor-not-allowed"
    # INPUT, TRACK and THUMB stay siblings in that order: Tailwind's peer-* only reaches later siblings.
    WRAPPER = "relative inline-flex h-[1.15rem] w-8 shrink-0"
    # Forced colors would paint the track and the thumb alike, so each state names system colors.
    TRACK_FORCED = "forced-colors:peer-checked:bg-[Highlight] " \
                   "forced-colors:peer-disabled:border-[GrayText] forced-colors:peer-disabled:opacity-100 " \
                   "forced-colors:peer-checked:peer-disabled:bg-[GrayText]"
    THUMB_FORCED = "forced-colors:bg-[CanvasText] forced-colors:peer-checked:bg-[HighlightText] " \
                   "forced-colors:peer-disabled:bg-[GrayText] forced-colors:peer-checked:peer-disabled:bg-[Canvas]"
    # The input paints nothing, so focus shows here, spelled out because `focus-ring` can't be peer-projected.
    # Invalid thickens the border: forced colors repaint a color and drop a ring (#258).
    TRACK   = "pointer-events-none absolute inset-0 rounded-full border border-border-control shadow-xs " \
              "peer-aria-invalid:border-2 peer-aria-invalid:border-danger " \
              "motion-safe:transition-all bg-surface-sunken peer-checked:bg-interactive peer-checked:border-transparent " \
              "peer-focus-visible:[outline:2px_solid_var(--color-interactive-focus)] peer-focus-visible:[outline-offset:2px] " \
              "peer-disabled:opacity-50 #{TRACK_FORCED}"
    # shadow-sm: the thumb is the card's own surface color, so without an
    # edge it vanishes against the unchecked track in both themes.
    THUMB   = "pointer-events-none absolute inset-y-0 left-px my-auto z-10 block size-4 rounded-full " \
              "bg-surface-raised shadow-sm ring-0 motion-safe:transition-transform " \
              "translate-x-0 peer-checked:translate-x-[calc(100%-2px)] #{THUMB_FORCED}"

    def initialize(label: nil, checked: false, invalid: false, describedby: nil, **html_attrs)
      @label = label
      @checked = checked
      @invalid = invalid
      @describedby = describedby
      @id = html_attrs[:id] || html_attrs[:name]&.gsub(/\W/, "_") || "switch_#{object_id}"
      @extra_class = html_attrs.delete(:class)
      @html_attrs = html_attrs
    end

    def call
      return content_tag(:div, switch_widget, class: cn(ROW, @extra_class)) if @label.blank?

      content_tag(:label, class: cn(ROW, LABEL, @extra_class)) do
        safe_join([ switch_widget, content_tag(:span, @label, class: TEXT) ])
      end
    end

    private

    def switch_widget
      content_tag(:span, class: TARGET) do
        content_tag(:span, class: WRAPPER) do
          safe_join([
            tag.input(**input_attrs),
            content_tag(:span, nil, class: TRACK),
            content_tag(:span, nil, class: THUMB, "aria-hidden": "true")
          ])
        end
      end
    end

    # Merged over the caller's attributes, so a caller can't replace the role or the ARIA.
    # No aria-checked: it goes stale on toggle, and the native `checked` already says it.
    def input_attrs
      attrs = @html_attrs.merge(type: "checkbox", id: @id, class: INPUT, role: "switch")
      attrs[:checked] = true if @checked
      attrs["aria-invalid"] = "true" if @invalid
      attrs["aria-describedby"] = @describedby if @describedby.present?
      attrs
    end
  end
end
