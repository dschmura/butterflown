# frozen_string_literal: true

require "digest"

module UI
  # What is chosen already, as a list of tags the person can remove.
  # Usage, options and the accessibility contract: docs/components/tag_group.md in the
  # modelrails_ui gem (`bundle show modelrails_ui`); live examples in Lookbook.
  class TagGroupComponent < ApplicationComponent
    TAG = "inline-flex min-h-input max-w-full items-center rounded-md border border-border-strong " \
          "bg-surface-raised px-3 text-sm font-medium text-text-body"
    # A full-height target, with an outline inside the tag's border.
    LINK = "inline-flex min-h-input min-w-0 items-center break-words underline underline-offset-2 " \
           "rounded-sm hover:text-text-heading focus-ring"
    REMOVE = "-me-3 inline-flex size-11 shrink-0 items-center justify-center rounded-md " \
             "hover:bg-surface-sunken hover:text-text-heading focus-ring"

    renders_many :items, ->(label:, value:, href: nil) do
      check_item(label, value)
      content_tag(:li, id: "#{@id}-#{Digest::SHA256.hexdigest(value.to_s).first(10)}", class: TAG, data: item_data(label, value)) do
        safe_join([ item_text(label, href), remove_button(label), hidden_input(value) ].compact)
      end
    end
    renders_one :empty

    # label_hidden:   names the group with aria-label, for a page that already shows the label
    # include_hidden: sends one blank value, so removing every tag isn't read as "no change"
    # describedby:, invalid: and required: come from form_field. ARIA has no "required" for a group.
    def initialize(label:, name: nil, label_hidden: false, include_hidden: true, describedby: nil, invalid: false, required: false, **html_attrs)
      raise ArgumentError, "UI::TagGroupComponent label: can't be blank. It names the group." if label.blank?

      @label = label
      @name = name.to_s.end_with?("[]") ? name.to_s : "#{name}[]" if name.present?
      @label_hidden = label_hidden
      @include_hidden = include_hidden
      @describedby = describedby
      @invalid = invalid
      @html_attrs = html_attrs.symbolize_keys
      @extra_class = @html_attrs.delete(:class)
      @id = @html_attrs.delete(:id).presence || name.to_s.gsub(/[^[:alnum:]]+/, "_").gsub(/\A_+|_+\z/, "")
      raise ArgumentError, "UI::TagGroupComponent: Pass name: or id:. Without either, two groups could get the same id." if @id.blank?

      @values = []
    end

    def call
      content_tag(:div, **group_attrs) do
        safe_join([ label_tag, (hidden_input("") if @include_hidden), list, empty_text, status ].compact)
      end
    end

    private

    def group_attrs
      naming = @label_hidden ? { "aria-label": @label } : { "aria-labelledby": "#{@id}-label" }
      merge_html_attrs({ id: @id, role: "group", tabindex: "-1", class: cn("space-y-2 rounded-md focus-ring", @extra_class),
                         "aria-describedby": @describedby, "aria-invalid": ("true" if @invalid),
                         data: { controller: controllers }, **naming }, @html_attrs)
    end

    # A controller of yours runs beside this one.
    def controllers
      [ "tag-group", @html_attrs[:data].to_h.symbolize_keys[:controller] ].compact.join(" ")
    end

    def label_tag
      content_tag(:span, @label, id: "#{@id}-label", class: "block text-sm font-medium text-text-body") unless @label_hidden
    end

    # The role, because Safari drops it from a list without bullets.
    def list
      content_tag(:ul, safe_join(items), role: "list", class: "flex flex-wrap gap-2", hidden: items.empty?,
        data: { tag_group_target: "list" })
    end

    def empty_text
      words = empty? ? empty : I18n.t("modelrails_ui.tag_group.empty", default: "None")
      content_tag(:div, words, class: "text-sm text-text-body", hidden: items.any?, data: { tag_group_target: "empty" })
    end

    # Here and empty from the start, because a screen reader announces only what changes in it.
    def status
      content_tag(:div, nil, role: "status", class: "sr-only", data: { tag_group_target: "status" })
    end

    def item_data(label, value)
      { tag_group_target: "item", value: value.to_s, label: label,
        removed_text: I18n.t("modelrails_ui.tag_group.removed", label: label, default: "Removed %{label}") }
    end

    # Hidden until the controller connects, because it does nothing without it.
    def remove_button(label)
      content_tag(:button, remove_icon, type: "button", hidden: true, class: REMOVE,
        "aria-label": I18n.t("modelrails_ui.tag_group.remove", label: label, default: "Remove %{label}"),
        data: { tag_group_target: "remove", action: "tag-group#remove keydown.enter->tag-group#ignoreHeldKey" })
    end

    def remove_icon
      content_tag(:svg, tag.path(d: "M18 6 6 18M6 6l12 12"),
        xmlns: "http://www.w3.org/2000/svg", viewBox: "0 0 24 24", fill: "none", stroke: "currentColor",
        "stroke-width": "2", "stroke-linecap": "round", "aria-hidden": "true", focusable: "false", class: "size-4")
    end

    def item_text(label, href)
      href ? content_tag(:a, label, href: href, class: LINK) : content_tag(:span, label, class: "min-w-0 break-words")
    end

    def hidden_input(value)
      tag.input(type: "hidden", name: @name, value: value) if @name
    end

    def check_item(label, value)
      raise ArgumentError, "UI::TagGroupComponent: with_item label: can't be blank. It names the tag." if label.blank?
      raise ArgumentError, "UI::TagGroupComponent: with_item value: can't be blank. It is what the form sends." if value.to_s.blank?
      raise ArgumentError, "UI::TagGroupComponent: two tags have the value #{value.to_s.inspect}. Give each its own." if @values.include?(value.to_s)

      @values << value.to_s
    end
  end
end
