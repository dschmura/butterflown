# frozen_string_literal: true

module UI
  # An inline contextual message banner — NOT the flash/toast pipeline.
  # Usage, options and the accessibility contract: docs/components/alert.md in the
  # modelrails_ui gem (`bundle show modelrails_ui`); live examples in Lookbook.
  class AlertComponent < ApplicationComponent
    OUTER_CLASSES = "relative grid w-full grid-cols-[0_1fr] items-start gap-y-0.5 rounded-lg border " \
                    "px-4 py-3 text-sm has-[>svg]:grid-cols-[calc(var(--spacing)*5)_1fr] " \
                    "has-[>svg]:gap-x-3 [&>svg]:size-5 [&>svg]:translate-y-0.5 [&>svg]:text-current"

    # Signal levels share the tinted-surface treatment used by the toast cards
    # (`bg-<level>-surface` + `border-<level>-border` + `text-<level>`), so an alert
    # reads its severity the same way a toast does. `text-<level>` (no `/90` opacity
    # modifier — that would lower contrast below the AAA 7:1 floor on the description).
    VARIANTS = {
      neutral: "bg-surface-raised text-text-body",
      info:    "bg-info-surface border-info-border text-info [&>svg]:text-current *:data-[slot=alert-description]:text-info",
      success: "bg-success-surface border-success-border text-success [&>svg]:text-current *:data-[slot=alert-description]:text-success",
      warning: "bg-warning-surface border-warning-border text-warning [&>svg]:text-current *:data-[slot=alert-description]:text-warning",
      danger:  "bg-danger-surface border-danger-border text-danger [&>svg]:text-current *:data-[slot=alert-description]:text-danger"
    }.freeze

    # Tone → severity glyph (Heroicons-style stroke paths, identical to the toaster's
    # so an alert and a toast at the same level read the same): info circle, check
    # circle, warning triangle, danger circle-x. Distinct shapes keep severity legible
    # without relying on color alone (WCAG 1.4.1). `neutral` has no glyph — it isn't a
    # signal level, and reusing another tone's shape would defeat the non-color cue.
    ICONS = {
      neutral: nil,
      info:    "M13 16h-1v-4h-1m1-4h.01M21 12a9 9 0 1 1-18 0 9 9 0 0 1 18 0z",
      success: "M9 12l2 2 4-4m6 2a9 9 0 1 1-18 0 9 9 0 0 1 18 0z",
      warning: "M12 9.36v3.52m0 3.52h.01M10.5 4.84L3.04 17.28a1.76 1.76 0 0 0 1.51 2.64h14.91a1.76 1.76 0 0 0 1.51-2.64L13.5 4.84a1.76 1.76 0 0 0-3.01 0z",
      danger:  "M10 14l2-2m0 0l2-2m-2 2l-2-2m2 2l2 2m7-2a9 9 0 1 1-18 0 9 9 0 0 1 18 0z"
    }.freeze

    # The two tones `variant:` had another name for, so an error can say what to write.
    OLD_VARIANTS = { default: :neutral, destructive: :danger }.freeze

    # Live-region semantics by urgency: only `danger` is urgent (assertive); the
    # neutral tone and info/success/warning announce politely.
    ROLES = { neutral: "status", info: "status", success: "status", warning: "status", danger: "alert" }.freeze
    LIVE  = { neutral: "polite", info: "polite", success: "polite", warning: "polite", danger: "assertive" }.freeze

    renders_one :alert_title, "UI::AlertComponent::TitleComponent"
    renders_one :alert_description, "UI::AlertComponent::DescriptionComponent"

    # title: and description: are kwarg shorthands for plain-text content.
    # Use slots (with_alert_title / with_alert_description) for rich HTML.
    # Slots take precedence over kwargs when both are provided.
    # icon: true renders the tone's severity glyph (ICONS); false suppresses it.
    # role: overrides the tone's live-region role (e.g. :note for persistent context)
    # and suppresses aria-live entirely — see the comment in #call.
    def initialize(tone: :neutral, title: nil, description: nil, icon: true, role: nil, **html_attrs)
      refuse_variant(html_attrs[:variant]) if html_attrs.key?(:variant)
      @tone = coerce_tone(tone)
      @title = title
      @description = description
      @icon = icon
      @role_override = role
      @extra_class = html_attrs.delete(:class)
      @html_attrs = html_attrs
    end

    def call
      content_tag(:div, safe_join([ tone_icon, resolved_title, resolved_description ].compact),
        **@html_attrs,
        role: @role_override || ROLES.fetch(@tone),
        # role overrides (e.g. :note for persistent context) are NOT live regions
        "aria-live": (@role_override ? nil : LIVE.fetch(@tone)),
        class: cn(OUTER_CLASSES, VARIANTS.fetch(@tone), @extra_class))
    end

    class TitleComponent < ApplicationComponent
      CLASSES = "col-start-2 line-clamp-1 min-h-4 font-medium tracking-tight"

      def call
        content_tag(:h5, content, class: CLASSES)
      end
    end

    class DescriptionComponent < ApplicationComponent
      CLASSES = "col-start-2 grid justify-items-start gap-1 text-sm text-text-muted [&_p]:leading-relaxed"

      def call
        content_tag(:div, content, class: CLASSES, data: { slot: "alert-description" })
      end
    end

    private

    # Raises in production too. As an HTML attribute it would leave a red alert neutral.
    def refuse_variant(given)
      name = given.to_s.to_sym
      tone = OLD_VARIANTS.fetch(name, name)
      raise ArgumentError, "alert: use tone: #{tone.inspect} instead of variant: #{given.to_sym.inspect}" if VARIANTS.key?(tone)

      raise ArgumentError, "alert: use tone: instead of variant: #{given.inspect}. Tones: #{VARIANTS.keys.join(", ")}"
    end

    # An unknown tone raises, except in production, where it shows as neutral.
    def coerce_tone(tone)
      tone = tone.to_sym
      return tone if VARIANTS.key?(tone)

      unless defined?(Rails) && Rails.respond_to?(:env) && Rails.env.production?
        raise ArgumentError,
          "UI::AlertComponent: unknown tone #{tone.inspect}. " \
          "Expected one of: #{VARIANTS.keys.join(", ")}."
      end

      :neutral
    end

    # The tone's severity glyph as a direct `>svg` child of the root — OUTER_CLASSES
    # sizes/colors it and switches the grid to the icon column via `has-[>svg]`.
    # `aria-hidden` because the icon is decorative: severity is already conveyed
    # programmatically (role + aria-live) and by the caller's title/description.
    def tone_icon
      return unless @icon && (path = ICONS.fetch(@tone))

      content_tag(:svg,
        content_tag(:path, nil, d: path,
          "stroke-linecap": "round", "stroke-linejoin": "round"),
        xmlns: "http://www.w3.org/2000/svg", viewBox: "0 0 24 24",
        fill: "none", stroke: "currentColor", "stroke-width": "2",
        "aria-hidden": "true")
    end

    def resolved_title
      alert_title || (@title && content_tag(:h5, @title, class: TitleComponent::CLASSES))
    end

    def resolved_description
      return alert_description if alert_description

      @description && content_tag(:div, @description,
        class: DescriptionComponent::CLASSES,
        data: { slot: "alert-description" })
    end
  end
end
