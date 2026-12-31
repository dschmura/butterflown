# frozen_string_literal: true

module UI
  class WysiwygComponent < ApplicationComponent
    # A rich-text field that sends HTML with its form.
    # Usage, options and the accessibility contract: docs/components/wysiwyg.md in the
    # modelrails_ui gem (`bundle show modelrails_ui`); live examples in Lookbook.

    ADAPTERS = %w[trix lexxy].freeze

    # Focus is shown on the editor itself (focus-ring); the wrapper echoes it with
    # an offset outline (never a box-shadow ring — it'd be clipped by overflow).
    WRAPPER_CLS = "rounded-md border border-border-strong bg-surface-raised shadow-xs " \
                  "focus-within:outline focus-within:outline-2 focus-within:outline-offset-2 " \
                  "focus-within:outline-border-strong"

    TOOLBAR_CLS = "gap-0.5 rounded-none border-0 border-b bg-transparent px-1.5 py-1"

    INVALID_CLS = "border-2 border-danger"

    # Toolbar toggle button: AAA target size, semantic tokens, offset focus-ring
    # (never focus:ring-*), and an active surface keyed off aria-pressed.
    TOOLBAR_BTN_CLS = "inline-flex min-h-input min-w-11 items-center justify-center rounded-md " \
                      "text-text-body hover:bg-surface-sunken hover:text-text-heading " \
                      "aria-pressed:bg-surface-sunken aria-pressed:text-text-heading " \
                      "focus-ring motion-safe:transition"

    # Trix's own colours can't be read in a dark theme, and its styles come after ours; hence each "!".
    ADDRESS_CLS = "bg-surface-raised! aria-invalid:border-2 aria-invalid:border-danger"
    READABLE = "empty:before:text-text-muted! [&_[style*=highlight]]:bg-interactive-subtle!"

    # Tailwind takes the marks off lists and links.
    MARKS = "[&_a]:underline [&_ul]:list-disc [&_ul]:ps-6 [&_ol]:list-decimal [&_ol]:ps-6"

    EDITOR_CLS = "trix-content block min-h-[200px] px-3 py-2 text-sm text-text-body focus-ring #{READABLE} #{MARKS}"

    BULLETS = "M3 5h.01M3 12h.01M3 19h.01M8 5h13M8 12h13M8 19h13"
    NUMBERS = "M11 5h10M11 12h10M11 19h10M4 4h1v5M4 9h2M6.5 20H3.4c0-1 2.6-1.9 2.6-3.5a1.5 1.5 0 0 0-2.6-1"

    # The Trix attribute each button changes, and the key that does the same with Ctrl or Command.
    TOOLBAR_BUTTONS = [
      { attribute: "bold",   key: "bold",   default: "Bold",          glyph: "B", shortcut: "b" },
      { attribute: "italic", key: "italic", default: "Italic",        glyph: "I", shortcut: "i" },
      { attribute: "strike", key: "strike", default: "Strikethrough", glyph: "S" },
      { attribute: "href",   key: "link",   default: "Link",          glyph: "Link", shortcut: "k" },
      { attribute: "bullet", key: "bullet", default: "Bulleted list", icon: BULLETS },
      { attribute: "number", key: "number", default: "Numbered list", icon: NUMBERS }
    ].freeze

    def initialize(name:, adapter: :trix, value: nil, placeholder: nil,
                   toolbar: true, label: nil, id: nil, describedby: nil, invalid: false, required: false, **html_attrs)
      refuse_height if html_attrs.key?(:height)
      @name        = name
      @adapter     = normalize_adapter(adapter)
      @value       = value
      @placeholder = placeholder
      @toolbar     = toolbar
      @label       = label
      @extra_class = html_attrs.delete(:class)
      @html_attrs  = html_attrs
      @labelled    = id.present?
      @id          = id.presence || name.to_s.gsub(/[^[:alnum:]]+/, "_").gsub(/\A_+|_+\z/, "")
      @describedby = describedby
      @invalid     = invalid
      @required    = required
      @input_id    = "#{@id}-input"
      @toolbar_id  = "#{@id}-toolbar"
    end

    def call
      return lexxy_markup if @adapter == "lexxy"

      content_tag(:div, trix_markup, **merge_html_attrs({ class: cn(WRAPPER_CLS, (INVALID_CLS if @invalid), @extra_class), data: wiring }, @html_attrs))
    end

    private

    # Out here so they run after Trix's own listeners, which are on its toolbar.
    ACTIONS = "trix-attributes-change->wysiwyg#showPressed click->wysiwyg#checkAddress keydown->wysiwyg#checkAddress " \
              "trix-file-accept->wysiwyg#refuseFile turbo:before-morph-element->wysiwyg#keepText"
    private_constant :ACTIONS

    # The caller's controller and action run beside ours.
    def wiring
      given = @html_attrs[:data].to_h.symbolize_keys
      { controller: "wysiwyg #{given[:controller]}".strip,
        action: "#{ACTIONS} #{given[:action]}".strip,
        wysiwyg_address_error_value: I18n.t("modelrails_ui.wysiwyg.address_error", default: "Enter a full address, starting with https://") }
    end

    # Fail loud: an unknown adapter is a caller bug, not a silent fallback.
    def normalize_adapter(adapter)
      value = adapter.to_s
      return value if ADAPTERS.include?(value)
      raise ArgumentError, "wysiwyg: Quill support was removed in 0.30. Use adapter: :lexxy or :trix." if value == "quill"

      raise ArgumentError,
        "Unknown wysiwyg adapter #{adapter.inspect}. Expected one of: #{ADAPTERS.join(', ')}."
    end

    # As an HTML attribute it would do nothing, and say nothing.
    def refuse_height
      raise ArgumentError, "wysiwyg: height: went with Quill in 0.30. The editor grows with its text."
    end

    # An id is there for a <label>, and an aria-label would hide what that says.
    def editor_label
      return @label if @label || @labelled

      I18n.t("modelrails_ui.wysiwyg.label", default: "Rich text editor")
    end

    def field_attrs
      { id: @id, placeholder: @placeholder, required: @required, "aria-label": editor_label,
        "aria-describedby": @describedby.presence, "aria-invalid": ("true" if @invalid), "aria-required": ("true" if @required) }
    end

    # Lexxy brings its own toolbar, border and focus style, and sends its own value.
    def lexxy_markup
      editor = tag.send(:"lexxy-editor", nil, **field_attrs, name: @name, value: @value,
        attachments: "false", toolbar: ("false" unless @toolbar), class: "lexxy-content block w-full")
      content_tag(:div, editor, **merge_html_attrs({ class: cn(("rounded-md #{INVALID_CLS}" if @invalid), @extra_class) }, @html_attrs))
    end

    def trix_markup
      safe_join([
        tag.input(type: "hidden", id: @input_id, name: @name, value: @value),
        (@toolbar ? trix_toolbar : no_toolbar),
        tag.send(:"trix-editor",
          input: @input_id,
          toolbar: @toolbar_id,
          **field_attrs,
          role: "textbox",
          "aria-multiline": "true",
          class: EDITOR_CLS)
      ])
    end

    # In place of Trix's own, whose buttons can't be reached from the keyboard.
    def trix_toolbar
      buttons = render(UI::ToolbarComponent.new(label: I18n.t("modelrails_ui.wysiwyg.toolbar", default: "Formatting"), class: TOOLBAR_CLS)) do
        safe_join(TOOLBAR_BUTTONS.map { |button| trix_toolbar_button(**button) })
      end
      tag.send(:"trix-toolbar", safe_join([ buttons, link_form ]), id: @toolbar_id)
    end

    # Without a toolbar to point at, or with an empty one, Trix adds its own buttons.
    def no_toolbar = tag.send(:"trix-toolbar", tag.span(hidden: true), id: @toolbar_id)

    def trix_toolbar_button(attribute:, key:, default:, glyph: nil, icon: nil, shortcut: nil)
      content_tag(:button, glyph || svg_icon(icon),
        type: "button",
        class: TOOLBAR_BTN_CLS,
        "aria-pressed": "false",
        "aria-label": I18n.t("modelrails_ui.wysiwyg.#{key}", default: default),
        data: { trix_attribute: attribute, trix_key: shortcut, wysiwyg_target: "button", action: "wysiwyg#press" })
    end

    def svg_icon(path)
      content_tag(:svg, tag.path(d: path), xmlns: "http://www.w3.org/2000/svg", viewBox: "0 0 24 24", fill: "none",
        stroke: "currentColor", "stroke-width": "2", "stroke-linecap": "round", "stroke-linejoin": "round",
        "aria-hidden": "true", class: "size-4")
    end

    # Trix shows, hides and reads this by its data attributes. The box is disabled while it is hidden, so
    # it isn't sent with the form.
    def link_form
      id = "#{@input_id}-address"
      tag.div(data: { trix_dialog: "href", trix_dialog_attribute: "href" }) do
        tag.div(class: "space-y-2 border-b border-border p-3") do
          safe_join([
            render(UI::LabelComponent.new(I18n.t("modelrails_ui.wysiwyg.address", default: "Link address"), for: id)),
            render(UI::InputComponent.new(type: "url", id: id, name: "href", required: true, disabled: true, describedby: "#{id}-error",
              class: ADDRESS_CLS, data: { trix_input: true, trix_validate_href: true, wysiwyg_target: "address" })),
            tag.p(id: "#{id}-error", role: "alert", class: "text-sm text-danger", data: { wysiwyg_target: "addressError" }),
            tag.div(class: "flex flex-wrap gap-2") { safe_join([ link_button("add_link", "Add link", "setAttribute"), link_button("remove_link", "Remove link", "removeAttribute") ]) }
          ])
        end
      end
    end

    def link_button(key, default, method)
      render(UI::ButtonComponent.new(variant: :outline, tone: :neutral, data: { trix_method: method })) { I18n.t("modelrails_ui.wysiwyg.#{key}", default: default) }
    end
  end
end
