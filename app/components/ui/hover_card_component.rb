# frozen_string_literal: true

module UI
  # A rich, supplemental card revealed on hover **and** keyboard focus of its trigger, driven by the `floating` controller's hover-intent: a short close-delay lets the pointer cross the trigger→card gap so the card's interactive content stays reachable and clickable.
  # Usage, options and the accessibility contract: docs/components/hover_card.md in the
  # modelrails_ui gem (`bundle show modelrails_ui`); live examples in Lookbook.
  class HoverCardComponent < ApplicationComponent
    renders_one :trigger

    CARD_BASE = "z-50 w-64 max-w-[calc(100vw-2rem)] rounded-lg border border-border bg-surface-overlay p-4 text-sm " \
                "text-text-body shadow-md " \
                "invisible opacity-0 transition-opacity duration-200 " \
                "group-data-[state=open]:visible group-data-[state=open]:opacity-100"

    # Placement on the `position-area` grid — 4 edges + 4 corners. Each value carries the
    # gap margin, the modern path (gated by `supports-[position-area]`: `fixed` + a
    # `position-area` value + `position-try-fallbacks` to keep it on-screen), and the
    # pre-Baseline `absolute` fallback offsets (`not-supports-`). A Tailwind class table —
    # one line per placement keeps it scannable.
    POSITIONS = {
      bottom:       "mt-2 supports-[position-area:bottom]:fixed supports-[position-area:bottom]:[position-area:bottom_center] supports-[position-area:bottom]:[position-try-fallbacks:flip-block] not-supports-[position-area:bottom]:absolute not-supports-[position-area:bottom]:top-full not-supports-[position-area:bottom]:left-1/2 not-supports-[position-area:bottom]:-translate-x-1/2",
      top:          "mb-2 supports-[position-area:bottom]:fixed supports-[position-area:bottom]:[position-area:top_center] supports-[position-area:bottom]:[position-try-fallbacks:flip-block] not-supports-[position-area:bottom]:absolute not-supports-[position-area:bottom]:bottom-full not-supports-[position-area:bottom]:left-1/2 not-supports-[position-area:bottom]:-translate-x-1/2",
      left:         "mr-2 supports-[position-area:bottom]:fixed supports-[position-area:bottom]:[position-area:center_left] supports-[position-area:bottom]:[position-try-fallbacks:flip-inline] not-supports-[position-area:bottom]:absolute not-supports-[position-area:bottom]:right-full not-supports-[position-area:bottom]:top-1/2 not-supports-[position-area:bottom]:-translate-y-1/2",
      right:        "ml-2 supports-[position-area:bottom]:fixed supports-[position-area:bottom]:[position-area:center_right] supports-[position-area:bottom]:[position-try-fallbacks:flip-inline] not-supports-[position-area:bottom]:absolute not-supports-[position-area:bottom]:left-full not-supports-[position-area:bottom]:top-1/2 not-supports-[position-area:bottom]:-translate-y-1/2",
      top_left:     "mb-2 supports-[position-area:bottom]:fixed supports-[position-area:bottom]:[position-area:top_left] supports-[position-area:bottom]:[position-try-fallbacks:flip-block] not-supports-[position-area:bottom]:absolute not-supports-[position-area:bottom]:bottom-full not-supports-[position-area:bottom]:left-0",
      top_right:    "mb-2 supports-[position-area:bottom]:fixed supports-[position-area:bottom]:[position-area:top_right] supports-[position-area:bottom]:[position-try-fallbacks:flip-block] not-supports-[position-area:bottom]:absolute not-supports-[position-area:bottom]:bottom-full not-supports-[position-area:bottom]:right-0",
      bottom_left:  "mt-2 supports-[position-area:bottom]:fixed supports-[position-area:bottom]:[position-area:bottom_left] supports-[position-area:bottom]:[position-try-fallbacks:flip-block] not-supports-[position-area:bottom]:absolute not-supports-[position-area:bottom]:top-full not-supports-[position-area:bottom]:left-0",
      bottom_right: "mt-2 supports-[position-area:bottom]:fixed supports-[position-area:bottom]:[position-area:bottom_right] supports-[position-area:bottom]:[position-try-fallbacks:flip-block] not-supports-[position-area:bottom]:absolute not-supports-[position-area:bottom]:top-full not-supports-[position-area:bottom]:right-0"
    }.freeze

    # id: card id; label: optional accessible name (→ role=group + aria-label);
    # side: edge :bottom | :top | :left | :right, or corner :top_left | :top_right | :bottom_left | :bottom_right
    # src: an address to load the content from, once the card opens. Needs an id:
    def initialize(id: nil, label: nil, side: :bottom, src: nil, **html_attrs)
      raise ArgumentError, "UI::HoverCardComponent src: needs an id:, which the answer is found by" if src && id.blank?

      @src         = src
      @id          = id || "hovercard-#{SecureRandom.hex(4)}"
      @label       = label
      @side        = coerce_enum(:side, side, POSITIONS)
      @extra_class = html_attrs.delete(:class)
      @html_attrs  = html_attrs
    end

    def call
      raise ArgumentError, "UI::HoverCardComponent requires a with_trigger slot" unless trigger?
      raise ArgumentError, "UI::HoverCardComponent takes src: or content, not both" if @src && content.present?

      content_tag(:span, **wrapper_attrs) do
        safe_join([ trigger, card ])
      end
    end

    private

    def wrapper_attrs
      merge_html_attrs({
        class: cn("group relative inline-block", @extra_class),
        style: "anchor-name: --#{@id}",
        data: add_caller_data(@html_attrs,
          controller: "floating",
          action: "mouseenter->floating#hoverOpen mouseleave->floating#hoverClose " \
                   "focusin->floating#hoverOpen focusout->floating#hoverClose " \
                   "keydown.esc->floating#hoverEscape")
      }, @html_attrs)
    end

    def card
      attrs = {
        id: @id,
        style: "position-anchor: --#{@id}",
        data: { floating_target: "panel" },
        class: cn(CARD_BASE, POSITIONS.fetch(@side))
      }
      if @label
        attrs[:role] = "group"
        attrs["aria-label"] = @label
      end
      content_tag(:div, @src ? content_for_later : content, **attrs)
    end

    # In a template, nothing loads. The controller takes it out when the card opens.
    def content_for_later
      deferred = UI::DeferredComponent.new(id: "#{@id}-content", src: @src, loading: :eager)
      content_tag(:template, render(deferred), data: { floating_target: "later" })
    end

    # Takes the caller's data out of attrs. Their controllers and actions run after the card's own.
    def add_caller_data(attrs, **wiring)
      nested = (attrs.delete(:data) || attrs.delete("data")).to_h
      names = attrs.keys.grep(/\Adata-/)
      flat = names.to_h { |name| [ name[/\Adata-(.+)/, 1], attrs.delete(name) ] }
      given = flat.merge(nested).transform_keys { |key| key.to_s.tr("-", "_").to_sym }

      given.merge(wiring) { |_key, theirs, ours| (ours.split | theirs.to_s.split).join(" ") }
    end

    def coerce_enum(name, value, map)
      key = value.to_sym
      return key if map.key?(key)

      raise ArgumentError, "UI::HoverCard unknown #{name}: #{value.inspect} (allowed: #{map.keys.join(", ")})"
    end
  end
end
