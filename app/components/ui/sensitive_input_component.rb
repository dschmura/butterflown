# frozen_string_literal: true

module UI
  # A masked field for a password, a token or an API key, with a button that shows it.
  # Usage, options and the accessibility contract: docs/components/sensitive_input.md in the
  # modelrails_ui gem (`bundle show modelrails_ui`); live examples in Lookbook.
  class SensitiveInputComponent < ApplicationComponent
    # The icons `copy` uses, because the same controller swaps them.
    CLIPBOARD = "M9 2h6a1 1 0 0 1 1 1v2a1 1 0 0 1-1 1H9a1 1 0 0 1-1-1V3a1 1 0 0 1 1-1Z " \
                "M16 4h2a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2h2"
    CHECK = "M20 6 9 17l-5-5"

    # copyable:     adds a button that copies the value without showing it
    # label_hidden: names the input with aria-label, for a page that already shows the label
    # html_attrs:   go to the input, with required:, invalid: and describedby: as in UI::InputComponent
    def initialize(name:, label:, value: nil, copyable: false, label_hidden: false, autocomplete: "off", **html_attrs)
      raise ArgumentError, "UI::SensitiveInputComponent name: can't be blank. Pass the field's name, such as \"service[api_key]\"." if name.blank?
      raise ArgumentError, "UI::SensitiveInputComponent label: can't be blank. Pass a noun, such as \"API key\"." if label.blank?

      @name = name
      @label = label
      @value = value
      @copyable = copyable
      @label_hidden = label_hidden
      @autocomplete = autocomplete
      @html_attrs = html_attrs.symbolize_keys
      @html_attrs.delete(:type)
      @id = @html_attrs.delete(:id).presence || name.to_s.gsub(/[^[:alnum:]]+/, "_").gsub(/\A_+|_+\z/, "")
    end

    def call
      content_tag(:div, class: "space-y-1", data: @copyable ? wiring.merge(copy_wiring) : wiring) do
        safe_join([ label_tag, row, (copy_messages if @copyable) ].compact)
      end
    end

    private

    def wiring
      show = I18n.t("modelrails_ui.sensitive_input.show", default: "Show")
      hide = I18n.t("modelrails_ui.sensitive_input.hide", default: "Hide")
      { slot: "control", controller: "sensitive-input",
        sensitive_input_show_value: show, sensitive_input_show_label_value: button_label(show),
        sensitive_input_hide_value: hide, sensitive_input_hide_label_value: button_label(hide) }
    end

    def copy_wiring
      { controller: "sensitive-input copy", state: "idle",
        copy_copied_value: I18n.t("modelrails_ui.copy.copied", label: @label, default: "Copied %{label} to the clipboard"),
        copy_failed_value: I18n.t("modelrails_ui.sensitive_input.copy_failed", label: @label,
          default: "Couldn't copy %{label}. Show it, then use your browser or device copy command.") }
    end

    # The visible word comes first, so someone who says "click Show" is understood.
    def button_label(action)
      I18n.t("modelrails_ui.sensitive_input.button_label", action: action, label: @label, default: "%{action} %{label}")
    end

    def label_tag
      return if @label_hidden

      render(UI::LabelComponent.new(@label, for: @id, required: @html_attrs[:required], data: { slot: "label" }))
    end

    def row
      content_tag(:div, class: "flex flex-wrap items-center gap-2") do
        safe_join([ input, toggle, (copy_button if @copyable) ].compact)
      end
    end

    # Browsers may send text they check for spelling to a server. form_draft skips password fields by
    # their type, and this one has another type while it is shown.
    def input
      attrs = { id: @id, name: @name, value: @value, class: cn("min-w-0 grow basis-48", @html_attrs.delete(:class)), autocomplete: @autocomplete,
                spellcheck: "false", autocapitalize: "none", autocorrect: "off",
                data: { sensitive_input_target: "input", form_draft_ignore: true } }
      attrs[:data][:copy_target] = "source" if @copyable
      attrs[:"aria-label"] = @label if @label_hidden
      render(UI::InputComponent.new(type: "password", **merge_html_attrs(attrs, @html_attrs)))
    end

    # Hidden until the controller connects, because it does nothing without it.
    def toggle
      render(UI::ButtonComponent.new(
        variant: :outline, tone: :neutral, hidden: true, "aria-controls": @id,
        data: { sensitive_input_target: "toggle", action: "mousedown->sensitive-input#keepFocus sensitive-input#toggle" }
      ))
    end

    def copy_button
      action = I18n.t("modelrails_ui.copy.action", default: "Copy")
      render(UI::ButtonComponent.new(
        variant: :outline, tone: :neutral, hidden: true, "aria-label": button_label(action),
        data: { sensitive_input_target: "copy", action: "copy#copy" }
      )) { safe_join([ icon(CLIPBOARD, target: "copyIcon"), icon(CHECK, target: "successIcon", hidden: true), content_tag(:span, action) ]) }
    end

    def icon(path, target:, hidden: false)
      content_tag(:svg, tag.path(d: path),
        xmlns: "http://www.w3.org/2000/svg", viewBox: "0 0 24 24", fill: "none",
        stroke: "currentColor", "stroke-width": "2", "stroke-linecap": "round", "stroke-linejoin": "round",
        "aria-hidden": "true", focusable: "false", hidden: hidden, class: "size-4 shrink-0", data: { copy_target: target })
    end

    # Here and empty from the start, because a screen reader announces only what changes in them.
    def copy_messages
      content_tag(:div, class: "min-h-5 text-xs") do
        safe_join([
          content_tag(:p, nil, role: "status", class: "text-text-body", data: { copy_target: "status" }),
          content_tag(:p, nil, role: "alert", class: "text-danger", data: { copy_target: "error" })
        ])
      end
    end
  end
end
