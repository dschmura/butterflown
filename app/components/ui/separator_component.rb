# frozen_string_literal: true

module UI
  # A thin rule that divides content along the horizontal or vertical axis.
  # Usage, options and the accessibility contract: docs/components/separator.md in the
  # modelrails_ui gem (`bundle show modelrails_ui`); live examples in Lookbook.
  class SeparatorComponent < ApplicationComponent
    ORIENTATIONS = {
      horizontal: "bg-border h-px w-full shrink-0",
      vertical: "bg-border h-full w-px shrink-0"
    }.freeze

    def initialize(orientation: :horizontal, decorative: true, label: nil, **html_attrs)
      @orientation = orientation.to_sym
      @decorative = decorative
      @label = label.presence
      validate_label! if @label
      @extra_class = html_attrs.delete(:class)
      @html_attrs = html_attrs
    end

    def call
      return labelled if @label

      attrs = {
        role: (@decorative ? "none" : "separator"),
        class: cn(ORIENTATIONS[@orientation], @extra_class)
      }
      # aria-orientation is invalid on role="none" — emit it only when the
      # separator is semantic (role="separator").
      attrs[:"aria-orientation"] = @orientation.to_s unless @decorative

      content_tag(:div, nil, **attrs, **@html_attrs)
    end

    private

    def labelled
      own = { class: cn("flex w-full items-center gap-3", @extra_class), data: { slot: "separator" } }
      content_tag(:div, **merge_html_attrs(own, @html_attrs)) do
        safe_join([ line, content_tag(:span, @label, class: "text-sm text-text-muted"), line ])
      end
    end

    # A border, not a background: forced colors would paint the background away.
    def line = content_tag(:div, nil, role: "none", class: "border-t border-border min-w-4 flex-1")

    # role="separator" hides its text from screen readers, so the label would be lost.
    def validate_label!
      return if @decorative && @orientation == :horizontal

      raise ArgumentError, "UI::SeparatorComponent: label: needs a horizontal, decorative separator. " \
                           "The label's text already marks the divide."
    end
  end
end
