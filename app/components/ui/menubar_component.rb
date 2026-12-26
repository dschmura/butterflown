# frozen_string_literal: true

module UI
  # A horizontal application menubar (WAI-ARIA APG menubar) — a `role="menubar"` of top-level items, each opening a submenu.
  # Usage, options and the accessibility contract: docs/components/menubar.md in the
  # modelrails_ui gem (`bundle show modelrails_ui`); live examples in Lookbook.
  class MenubarComponent < ApplicationComponent
    renders_many :menus, "UI::MenubarMenuComponent"

    BAR = "flex items-center gap-1 rounded-md border border-border bg-surface-raised p-1 shadow-xs"

    # label: the menubar's accessible name (aria-label), e.g. "Main". Required — a generic
    # default would silently pass axe's name-present check while leaving the role=menubar
    # container under-named (and ambiguous when a page has more than one).
    def initialize(label:, **html_attrs)
      @label = label
      @extra_class = html_attrs.delete(:class)
      @html_attrs = html_attrs
    end

    def call
      content_tag(:div, safe_join(menus),
        role: "menubar",
        "aria-label": @label,
        class: cn(BAR, @extra_class),
        data: add_caller_data(@html_attrs,
          controller: "menubar",
          menubar_menu_outlet: "[data-menubar-item]",
          action: "keydown->menubar#navigate focusin->menubar#syncRoving"),
        **@html_attrs)
    end

    private

    # Takes the caller's data out of attrs. It adds to our wiring and can't replace it.
    def add_caller_data(attrs, **wiring)
      nested = (attrs.delete(:data) || attrs.delete("data")).to_h
      names = attrs.keys.grep(/\Adata-/)
      flat = names.to_h { |name| [ name[/\Adata-(.+)/, 1], attrs.delete(name) ] }
      given = flat.merge(nested).transform_keys { |key| key.to_s.tr("-", "_").to_sym }

      given.merge(wiring) do |key, theirs, ours|
        %i[controller action].include?(key) ? (ours.split | theirs.to_s.split).join(" ") : ours
      end
    end
  end
end
