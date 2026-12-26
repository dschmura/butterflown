# frozen_string_literal: true

module UI
  # A menu of actions opened by right-clicking — or Shift+F10 / the ContextMenu key while the host has keyboard focus — on a host region, implementing the WAI-ARIA APG menu pattern via the shared `menu` Stimulus controller.
  # Usage, options and the accessibility contract: docs/components/context_menu.md in the
  # modelrails_ui gem (`bundle show modelrails_ui`); live examples in Lookbook.
  class ContextMenuComponent < ApplicationComponent
    renders_one :trigger

    # Each item is a real menuitem button (or an anchor when `href:` is given). `disabled:`
    # marks it `aria-disabled` (skipped by keyboard nav; activation rejected). `separator:`
    # renders a divider in source order. Caller `data:`/`class:` merge without clobbering
    # the menu wiring (el splats last). Identical to dropdown_menu's item model.
    renders_many :items, ->(separator: false, disabled: false, href: nil, **attrs, &block) do
      next content_tag(:div, "", role: "separator", class: SEPARATOR) if separator

      tag_name = href ? :a : :button
      el = {
        role: "menuitem",
        tabindex: "-1",
        class: cn(ITEM, attrs.delete(:class)),
        data: add_caller_data(attrs, menu_target: "item", action: "click->menu#activate")
      }
      el[:href] = href if href
      el[:type] = "button" unless href
      el[:"aria-disabled"] = "true" if disabled
      # `el` splats LAST so the ARIA/Stimulus wiring (role/tabindex/class/data) always wins
      # over caller attrs — callers may add attrs but cannot break the menu contract.
      content_tag(tag_name, capture(&block), **attrs, **el)
    end

    # Panel is `fixed` (positioned by the controller's `openAt`, not anchor positioning —
    # a context menu tethers to a point, not an element).
    PANEL = "fixed z-50 min-w-[8rem] rounded-md border border-border " \
            "max-h-[calc(100dvh-2rem)] scroll-py-1 overflow-x-hidden overflow-y-auto overscroll-contain " \
            "bg-surface-overlay p-1 text-text-body shadow-md outline-none"

    # Menu item — focus-visible AND hover share the highlight (roving focus must be visible);
    # disabled items inert + de-emphasised on semantic tokens; SVG normalised. (Identical to
    # dropdown_menu; AAA contrast adjudicated by the app 0b CI axe, not locally.)
    ITEM = "relative flex w-full cursor-pointer select-none items-center gap-2 rounded-sm " \
           "min-h-input px-2 py-1.5 text-sm outline-none " \
           "hover:bg-surface-sunken hover:text-text-heading " \
           "focus-visible:bg-surface-sunken focus-visible:text-text-heading " \
           "aria-disabled:pointer-events-none aria-disabled:opacity-60 aria-disabled:cursor-not-allowed " \
           "[&_svg]:pointer-events-none [&_svg]:shrink-0 [&_svg:not([class*='size-'])]:size-4 " \
           "[&_svg:not([class*='text-'])]:text-text-muted"
    SEPARATOR = "-mx-1 my-1 h-px bg-border"

    # id:         menu id (auto-generated if omitted; → aria-controls)
    # label:      explicit menu accessible name (aria-label). Omit to name the menu by the
    #             host region (aria-labelledby) — pass `label:` when the host is large/verbose.
    def initialize(id: nil, label: nil, **html_attrs)
      @id = id || "context-menu-#{SecureRandom.hex(4)}"
      @trigger_id = "#{@id}-trigger"
      @label = label
      @extra_class = html_attrs.delete(:class)
      @html_attrs = html_attrs
    end

    def call
      raise ArgumentError, "UI::ContextMenuComponent requires a with_trigger slot" unless trigger?

      content_tag(:div, **wrapper_attrs) do
        safe_join([ trigger_region, menu_panel ])
      end
    end

    private

    # Takes the caller's data out of attrs. It adds to our wiring and can't replace it.
    def add_caller_data(attrs, action:, **wiring)
      nested = (attrs.delete(:data) || attrs.delete("data")).to_h
      names = attrs.keys.grep(/\Adata-/)
      flat = names.to_h { |name| [ name[/\Adata-(.+)/, 1], attrs.delete(name) ] }
      given = flat.merge(nested).transform_keys { |key| key.to_s.tr("-", "_").to_sym }

      given.merge(wiring, action: "#{action} #{given[:action]}".split.uniq.join(" ")) do |key, theirs, ours|
        (key == :controller) ? (ours.split | theirs.to_s.split).join(" ") : ours
      end
    end

    def wrapper_attrs
      {
        class: cn("relative", @extra_class),
        data: add_caller_data(@html_attrs, controller: "menu", action: "click@document->menu#closeOnClickOutside")
      }.merge(@html_attrs)
    end

    def trigger_region
      content_tag(:div, trigger,
        id: @trigger_id,
        # A button opens on Enter, Space and the arrows, so openContextKey takes those too.
        # triggerKeydown opens the menu for an older controller, in the window's corner.
        role: "button",
        class: "select-none inline-flex min-h-input min-w-11 items-center",
        tabindex: "0",
        "aria-haspopup": "menu",
        "aria-expanded": "false",
        "aria-controls": @id,
        data: { menu_target: "trigger",
                action: "contextmenu->menu#openAt keydown->menu#openContextKey keydown->menu#triggerKeydown" })
    end

    def menu_panel
      content_tag(:div, safe_join(items),
        id: @id,
        role: "menu",
        "aria-labelledby": (@trigger_id unless @label),
        "aria-label": @label,
        tabindex: "-1",
        hidden: true,
        style: "top: 0; left: 0",
        data: { menu_target: "menu", action: "keydown->menu#navigate" },
        class: PANEL)
    end
  end
end
