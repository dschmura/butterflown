# frozen_string_literal: true

module UI
  # A named row or column of controls that act on the same thing.
  # Usage, options and the accessibility contract: docs/components/toolbar.md in the
  # modelrails_ui gem (`bundle show modelrails_ui`); live examples in Lookbook.
  class ToolbarComponent < ApplicationComponent
    BASE = "gap-2 rounded-lg border border-border bg-surface-raised p-2"

    ORIENTATIONS = {
      horizontal: "flex flex-wrap items-center",
      vertical: "inline-flex flex-col items-stretch"
    }.freeze

    def initialize(label:, orientation: :horizontal, **html_attrs)
      raise ArgumentError, "UI::ToolbarComponent label: can't be blank" if label.blank?

      @label = label
      @orientation = orientation.respond_to?(:to_sym) ? orientation.to_sym : orientation
      unless ORIENTATIONS.key?(@orientation)
        raise ArgumentError, "UI::ToolbarComponent orientation: must be one of #{ORIENTATIONS.keys.map(&:inspect).join(", ")}"
      end

      @html_attrs = html_attrs.symbolize_keys
      @extra_class = @html_attrs.delete(:class)
    end

    def call
      content_tag(:div, content, **merge_html_attrs({
        role: "toolbar",
        "aria-label": @label,
        "aria-orientation": @orientation,
        class: cn(BASE, ORIENTATIONS.fetch(@orientation), @extra_class),
        data: add_caller_data(controller: "toolbar",
          action: "keydown->toolbar#passMenuButton:capture keydown->toolbar#move focusin->toolbar#remember")
      }, @html_attrs))
    end

    private

    # Takes the caller's data out of the attributes. Their controller and action run beside ours.
    def add_caller_data(controller:, action:)
      nested = @html_attrs.delete(:data).to_h
      names = @html_attrs.keys.grep(/\Adata-/)
      flat = names.to_h { |name| [ name[/\Adata-(.+)/, 1], @html_attrs.delete(name) ] }
      given = flat.merge(nested).transform_keys { |key| key.to_s.tr("-", "_").to_sym }

      given.merge(controller: "#{controller} #{given[:controller]}".strip, action: "#{action} #{given[:action]}".strip)
    end
  end
end
