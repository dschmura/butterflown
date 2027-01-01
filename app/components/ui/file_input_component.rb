# frozen_string_literal: true

module UI
  class FileInputComponent < ApplicationComponent
    # Matches the host app's FILE_FIELD_CLASSES (state-independent).
    # Usage, options and the accessibility contract: docs/components/file_input.md in the
    # modelrails_ui gem (`bundle show modelrails_ui`); live examples in Lookbook.
    BASE = "block w-full text-sm text-text-body " \
           "file:mr-4 file:py-2 file:px-4 file:rounded-md file:border-0 file:text-sm file:font-medium " \
           "file:bg-interactive file:text-text-on-interactive hover:file:bg-interactive-hover " \
           "file:cursor-pointer file:min-h-input " \
           "disabled:cursor-not-allowed disabled:opacity-50 " \
           "aria-invalid:border-2 aria-invalid:border-danger "

    # Per-file pill for the show_selection list: the badge chip shape plus the
    # proven [:soft, :primary] color cell (bg-interactive-subtle + text-interactive
    # — the same AAA pairing UI::BadgeComponent ships; badges have no soft-neutral
    # cell, and inventing a new color pairing here is off-limits).
    PILL = "inline-flex w-fit shrink-0 items-center justify-center gap-1 overflow-hidden rounded-full " \
           "border border-transparent px-2 py-0.5 text-xs font-medium whitespace-nowrap " \
           "bg-interactive-subtle text-interactive"

    # A file with its picture, for `preview:`.
    ROW = "flex items-center gap-3 rounded-md border border-border-strong bg-surface-raised ps-3 text-sm text-text-body"
    PICTURE = "my-2 size-16 shrink-0 rounded object-cover"
    REMOVE = "ms-auto inline-flex size-11 shrink-0 items-center justify-center rounded-md " \
             "hover:bg-surface-sunken hover:text-text-heading focus-ring"

    # English fallbacks for the selection strings; hosts pass translated strings
    # via `selection_labels:` (i18n lives in the host app, not the gem).
    DEFAULT_SELECTION_LABELS = {
      one: "1 file selected: %{names}",
      many: "%{count} files selected: %{names}",
      none: "No files selected",
      remove: "Remove %{name}",
      removed: "Removed %{name}.",
      paste_hint: "You can also paste a file here.",
      refused: "That kind of file can't be added here."
    }.freeze

    # accept:   MIME types or extensions, e.g. "image/*" or ".pdf,.docx"
    # multiple: allow selecting multiple files
    # required/invalid/describedby: form + a11y wiring (see UI::InputComponent)
    # show_selection:   also render the selected file names as pills plus an sr-only
    #                   live-region announcement, synced by the `file-input` Stimulus
    #                   controller (default false = bare input, byte-unchanged) —
    #                   the native control alone only shows a count ("3 files")
    # preview:          as show_selection:, with each image shown, and a button to remove each file
    # paste:            as show_selection:, and takes a file pasted in its form. Needs id: or name:
    # selection_labels: host-supplied strings merged over DEFAULT_SELECTION_LABELS
    #                   (i18n; e.g. `{ many: t("uploads.many_selected") }` with
    #                   `%{count}`/`%{names}` placeholders)
    def initialize(accept: nil, multiple: false, required: false, invalid: false, describedby: nil,
                   show_selection: false, preview: false, paste: false, selection_labels: {}, **html_attrs)
      @accept = accept
      @multiple = multiple
      @required = required
      @invalid = invalid
      @describedby = describedby
      @preview = preview
      @paste = paste
      @show_selection = show_selection || preview || paste
      @selection_labels = DEFAULT_SELECTION_LABELS.merge(selection_labels.transform_keys(&:to_sym))
      @extra_class = html_attrs.delete(:class)
      @html_attrs = html_attrs
      raise ArgumentError, "UI::FileInputComponent paste: needs id: or name:" if @paste && field_id.blank?
    end

    def call
      # Default: a bare native input (output byte-identical to the pre-selection
      # component). With `show_selection:` the input is wrapped with the pill list,
      # pill <template>, and sr-only status region the `file-input` controller drives.
      return content_tag(:input, nil, **input_attrs, **@html_attrs) unless @show_selection

      content_tag(:div, data: {
        controller: "file-input",
        action: ("paste@document->file-input#paste" if @paste),
        file_input_paste_value: (true if @paste),
        file_input_one_value: @selection_labels[:one],
        file_input_many_value: @selection_labels[:many],
        file_input_none_value: @selection_labels[:none],
        file_input_remove_value: @selection_labels[:remove],
        file_input_removed_value: @selection_labels[:removed]
      }) do
        safe_join([ wired_input, *paste_texts, selection_list, pill_template, status_region ])
      end
    end

    private

    def input_attrs
      attrs = { type: "file", class: cn(BASE, @extra_class) }
      attrs[:accept] = @accept if @accept
      attrs[:multiple] = true if @multiple
      if @required
        attrs[:required] = true
        attrs["aria-required"] = "true"
      end
      attrs["aria-invalid"] = "true" if @invalid
      described_by = [ @describedby, (hint_id if @paste) ].compact_blank.join(" ")
      attrs["aria-describedby"] = described_by if described_by.present?
      attrs
    end

    # The input keeps every attr it has in bare mode; the controller wiring is
    # merged into `data:` so a caller-supplied `data:` hash survives.
    def wired_input
      attrs = input_attrs.merge(@html_attrs)
      attrs[:data] = (attrs[:data] || {}).merge(
        file_input_target: "input", action: "change->file-input#update"
      )
      content_tag(:input, nil, **attrs)
    end

    def field_id = (@html_attrs[:id].presence || @html_attrs[:name]).to_s.gsub(/[^[:alnum:]_-]+/, "_").delete_suffix("_")

    def hint_id = "#{field_id}-paste-hint"

    # The refusal is empty until there is one, because a screen reader announces only what changes in it.
    def paste_texts
      return [] unless @paste

      [ content_tag(:p, @selection_labels[:paste_hint], id: hint_id, class: "mt-2 text-sm text-text-body"),
        content_tag(:p, nil, role: "alert", class: "text-sm text-danger",
          data: { file_input_target: "refusal", text: @selection_labels[:refused] }) ]
    end

    # Starts hidden; the controller un-hides it only while it holds pills.
    def selection_list
      content_tag(:ul, nil, role: "list", hidden: true, class: @preview ? "mt-2 space-y-2" : "mt-2 flex flex-wrap gap-1.5",
        data: { file_input_target: "list" })
    end

    def pill_template
      content_tag(:template, data: { file_input_target: "pill" }) do
        @preview ? row : content_tag(:li, nil, class: PILL)
      end
    end

    # The picture needs no text of its own, with the file's name beside it.
    def row
      picture = tag.img(alt: "", hidden: true, class: PICTURE)
      name = content_tag(:span, nil, class: "min-w-0 break-words py-2", data: { name: "" })
      remove = content_tag(:button, remove_icon, type: "button", class: REMOVE,
        data: { action: "file-input#remove keydown.enter->file-input#ignoreHeldKey" })
      content_tag(:li, safe_join([ picture, name, remove ]), class: ROW)
    end

    def remove_icon
      content_tag(:svg, tag.path(d: "M18 6 6 18M6 6l12 12"),
        xmlns: "http://www.w3.org/2000/svg", viewBox: "0 0 24 24", fill: "none", stroke: "currentColor",
        "stroke-width": "2", "stroke-linecap": "round", "aria-hidden": "true", focusable: "false", class: "size-4")
    end

    # Always present in the DOM: a live region that exists from page load announces
    # reliably; un-hiding a populated one does not — so status is separate from the
    # visible list.
    def status_region
      content_tag(:span, nil, class: "sr-only", "aria-live": "polite",
        data: { file_input_target: "status" })
    end
  end
end
