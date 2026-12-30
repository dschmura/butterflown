# frozen_string_literal: true

module UI
  class ButtonComponent < ApplicationComponent
    # Applies the app's .btn-* classes (app/assets/tailwind/application.css @layer components).
    # Usage, options and the accessibility contract: docs/components/button.md in the
    # modelrails_ui gem (`bundle show modelrails_ui`); live examples in Lookbook.


    # The proven [variant, tone] pairs.
    COMBOS = {
      [ :solid, :primary ] => "btn-primary",
      [ :solid, :danger ] => "btn-danger",
      [ :outline, :neutral ] => "btn-secondary",
      [ :text, :primary ] => "btn-touch-target btn-text btn-text-interactive",
      [ :text, :danger ] => "btn-touch-target btn-text btn-text-danger"
    }.freeze

    # What each `variant:` meant before it had a `tone:`, so an error can say what to write.
    OLD_VARIANTS = {
      primary: [ :solid, :primary ],
      secondary: [ :outline, :neutral ],
      danger: [ :solid, :danger ],
      destructive: [ :solid, :danger ],
      text: [ :text, :primary ],
      text_interactive: [ :text, :primary ],
      text_danger: [ :text, :danger ]
    }.freeze

    # A8: :default keeps the standard horizontal padding; :icon is a 44×44 square.
    SIZES = { default: "", icon: "px-0 min-w-[var(--form-input-height)]" }.freeze

    # label — positional or keyword shorthand for plain-text buttons without a block.
    # href  — renders an <a> tag; sets tag: :a automatically.
    def initialize(label = nil, variant: :solid, tone: :primary, size: :default, href: nil, **html_attrs)
      @label = label || html_attrs.delete(:label)
      coerce_axes(variant, tone)
      @size = size.to_sym
      @tag = html_attrs.delete(:tag)
      @extra_class = html_attrs.delete(:class)
      @html_attrs = html_attrs

      if href
        @html_attrs[:href] = href
        @tag ||= :a
      end
    end

    def call
      body = content.presence || @label
      tag = @tag || :button
      attrs = @html_attrs.merge(class: component_classes)
      attrs[:type] ||= "button" if tag == :button && !attrs.key?(:type)
      content_tag(tag, body, **attrs)
    end

    private

    # An unproven pair raises, except in production, where it shows as the default button.
    # An old name raises there too: a Delete button must not turn into the default one.
    def coerce_axes(variant, tone)
      @variant, @tone = variant.to_sym, tone.to_sym
      return if COMBOS.key?([ @variant, @tone ])

      refuse_old_variant

      unless defined?(Rails) && Rails.respond_to?(:env) && Rails.env.production?
        raise ArgumentError,
          "UI::ButtonComponent: unproven cell [#{@variant.inspect}, #{@tone.inspect}]. " \
          "Proven cells: #{COMBOS.keys.map(&:inspect).join(", ")}."
      end

      @variant, @tone = :solid, :primary
    end

    def refuse_old_variant
      variant, tone = OLD_VARIANTS[@variant]
      return unless variant

      given = "variant: #{@variant.inspect}"
      given += ", tone: #{@tone.inspect}" unless @tone == :primary
      raise ArgumentError, "button: use variant: #{variant.inspect}, tone: #{tone.inspect} instead of #{given}"
    end

    def component_classes
      cn(COMBOS.fetch([ @variant, @tone ], COMBOS[[ :solid, :primary ]]), SIZES.fetch(@size, ""), @extra_class)
    end
  end
end
