# frozen_string_literal: true

module UI
  # A small status/category label — a compact, non-interactive pill that tags a surrounding item (a status, a count, a category).
  # Usage, options and the accessibility contract: docs/components/badge.md in the
  # modelrails_ui gem (`bundle show modelrails_ui`); live examples in Lookbook.
  class BadgeComponent < ApplicationComponent
    BASE = "inline-flex w-fit shrink-0 items-center justify-center gap-1 overflow-hidden rounded-full " \
           "border border-transparent px-2 py-0.5 text-xs font-medium whitespace-nowrap " \
           "transition-colors " \
           "aria-invalid:border-2 aria-invalid:border-danger " \
           "[&>svg]:pointer-events-none [&>svg]:size-3"

    # All 10 cells are AAA-proven (soft/neutral by spec/system/ui/badge_component_spec.rb). Signals
    # are tinted chips, never solid `bg-<level>`: those base tokens are text colors.
    COMBOS = {
      [ :solid, :primary ] => "bg-interactive text-text-on-interactive [a&]:hover:bg-interactive-hover",
      [ :soft, :primary ] => "bg-interactive-subtle text-interactive [a&]:hover:bg-interactive-subtle",
      [ :soft, :info ] => "bg-info-surface text-info border-info-border [a&]:hover:bg-info-hover",
      [ :soft, :success ] => "bg-success-surface text-success border-success-border [a&]:hover:bg-success-hover",
      [ :soft, :warning ] => "bg-warning-surface text-warning border-warning-border [a&]:hover:bg-warning-hover",
      [ :soft, :danger ] => "bg-danger-surface text-danger border-danger-border [a&]:hover:bg-danger-hover",
      [ :soft, :neutral ] => "bg-surface text-text-muted border-border [a&]:hover:bg-surface-sunken [a&]:hover:text-text-heading",
      [ :outline, :neutral ] => "border-border text-text-heading [a&]:hover:bg-surface-sunken [a&]:hover:text-text-heading",
      [ :ghost, :neutral ] => "[a&]:hover:bg-surface-sunken [a&]:hover:text-text-heading",
      [ :link, :primary ] => "text-interactive underline-offset-4 [a&]:hover:underline"
    }.freeze

    # What each `variant:` meant before it had a `tone:`, so an error can say what to write.
    OLD_VARIANTS = {
      default: [ :solid, :primary ], secondary: [ :soft, :primary ], info: [ :soft, :info ],
      success: [ :soft, :success ], warning: [ :soft, :warning ], danger: [ :soft, :danger ],
      destructive: [ :soft, :danger ], outline: [ :outline, :neutral ], ghost: [ :ghost, :neutral ],
      link: [ :link, :primary ]
    }.freeze

    # label   — positional or keyword shorthand for plain-text badges without a block.
    # variant — shape axis (see COMBOS).
    # tone    — signal axis (see COMBOS).
    # href    — renders an <a> tag (a clickable tag/filter link); sets tag: :a automatically.
    def initialize(label = nil, variant: :solid, tone: :primary, href: nil, **html_attrs)
      @label = label || html_attrs.delete(:label)
      coerce_axes(variant, tone)
      @tag = html_attrs.delete(:tag)
      @extra_class = html_attrs.delete(:class)
      @html_attrs = html_attrs

      if href
        @html_attrs[:href] = href
        @tag ||= :a
        @extra_class = [ @extra_class, "min-h-input focus-ring" ].compact.join(" ")
      end
    end

    def call
      content_tag(@tag || :span, content.presence || @label,
        class: cn(BASE, COMBOS.fetch([ @variant, @tone ], COMBOS[[ :solid, :primary ]]), @extra_class),
        "data-variant": @variant, "data-tone": @tone,
        **@html_attrs)
    end

    private

    # An unproven pair raises, except in production, where it shows as the default badge.
    # An old name raises there too: a "Failed" badge must not turn into the default one.
    def coerce_axes(variant, tone)
      @variant, @tone = variant.to_sym, tone.to_sym
      return if COMBOS.key?([ @variant, @tone ])

      refuse_old_variant

      unless defined?(Rails) && Rails.respond_to?(:env) && Rails.env.production?
        raise ArgumentError,
          "UI::BadgeComponent: unproven cell [#{@variant.inspect}, #{@tone.inspect}]. " \
          "Expected one of: #{COMBOS.keys.map(&:inspect).join(", ")}."
      end

      @variant, @tone = :solid, :primary
    end

    def refuse_old_variant
      variant, tone = OLD_VARIANTS[@variant]
      return unless variant

      given = "variant: #{@variant.inspect}"
      given += ", tone: #{@tone.inspect}" unless @tone == :primary
      raise ArgumentError, "badge: use variant: #{variant.inspect}, tone: #{tone.inspect} instead of #{given}"
    end
  end
end
