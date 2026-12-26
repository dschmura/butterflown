# frozen_string_literal: true

module UI
  # A nested list for things that hold other things, such as folders and pages.
  # Usage, options and the accessibility contract: docs/components/tree.md in the
  # modelrails_ui gem (`bundle show modelrails_ui`); live examples in Lookbook.
  class TreeComponent < ApplicationComponent
    module Shared
      private

      # An item's id comes from the labels above it, so a refresh finds the same item again.
      def place(items, parent_id:, level:)
        seen = Hash.new(0)
        items.each.with_index(1) do |item, position|
          twin = seen[item.label] += 1
          key = ActiveSupport::Digest.hexdigest("#{parent_id}/#{item.label}/#{twin}").first(8)
          item.place_at(id: "#{@tree_id}-#{key}", tree_id: @tree_id, level: level, position: position, size: items.size)
        end
      end

      # Takes the caller's data out of the attributes. Their controller and action run beside ours.
      def add_caller_data(**wiring)
        nested = @html_attrs.delete(:data).to_h
        names = @html_attrs.keys.grep(/\Adata-/)
        flat = names.to_h { |name| [ name[/\Adata-(.+)/, 1], @html_attrs.delete(name) ] }
        given = flat.merge(nested).transform_keys { |key| key.to_s.tr("-", "_").to_sym }

        given.merge(wiring) do |name, theirs, ours|
          %i[controller action].include?(name) ? "#{ours} #{theirs}" : ours
        end
      end
    end

    include Shared

    renders_many :items, "UI::TreeComponent::ItemComponent"

    def initialize(label:, **html_attrs)
      raise ArgumentError, "UI::TreeComponent label: can't be blank" if label.blank?

      @label = label
      @html_attrs = html_attrs.symbolize_keys
      @extra_class = @html_attrs.delete(:class)
      @tree_id = @html_attrs.delete(:id).presence || "tree-#{ActiveSupport::Digest.hexdigest(label).first(8)}"
    end

    def render? = items?

    def call
      place(items, parent_id: @tree_id, level: 1)
      tag.ul(safe_join(items), **merge_html_attrs({
        id: @tree_id,
        role: "tree",
        "aria-label": @label,
        class: cn("text-sm text-text-body", @extra_class),
        data: add_caller_data(controller: "tree", action: "keydown->tree#move focusin->tree#remember click->tree#press")
      }, @html_attrs))
    end

    class ItemComponent < ApplicationComponent
      include Shared

      # The current row is bold too, because forced colors drops its background.
      ROW = "group/row focus-ring flex min-h-input w-full items-center gap-2 rounded-md px-2 " \
            "aria-[current]:bg-interactive-subtle aria-[current]:font-semibold aria-[current]:text-interactive"
      # Interactive text on the sunken surface is under 7:1, so the current row keeps its own.
      PRESSABLE = "cursor-pointer hover:bg-surface-sunken aria-[current]:hover:bg-interactive-subtle"
      CHEVRON = "size-4 motion-safe:transition-transform rtl:-scale-x-100 " \
                "group-aria-expanded/row:rotate-90 rtl:group-aria-expanded/row:-rotate-90"

      # Keeps a closed list from flashing open before the controller runs.
      GROUP = "ps-6 data-[start=closed]:[@media(scripting:enabled)]:hidden"

      renders_many :items, "UI::TreeComponent::ItemComponent"

      attr_reader :label

      def initialize(label:, href: nil, expanded: false, **html_attrs)
        raise ArgumentError, "UI::TreeComponent item label: can't be blank" if label.blank?

        @label = label
        @href = href
        @expanded = expanded
        @html_attrs = html_attrs.symbolize_keys
        @extra_class = @html_attrs.delete(:class)
      end

      def place_at(id:, tree_id:, level:, position:, size:)
        @id, @tree_id, @level, @position, @size = id, tree_id, level, position, size
      end

      def call
        place(items, parent_id: @id, level: @level + 1)
        inside = safe_join(items)
        tag.li(safe_join([ row, (group(inside) if items?) ]), role: "none")
      end

      # The items inside are only known once they have been rendered.
      def holds_current? = current? || items.any?(&:holds_current?)

      private

      def current?
        value = @html_attrs[:"aria-current"] || @html_attrs[:aria].to_h.symbolize_keys[:current]
        value.present? && value.to_s != "false"
      end

      def starts_open? = @expanded || (@href.present? && holds_current?)

      def row
        own = {
          id: @id, role: "treeitem", class: cn(ROW, (PRESSABLE if @href || items?), @extra_class),
          "aria-level": @level, "aria-posinset": @position, "aria-setsize": @size,
          data: add_caller_data(tree_target: "item")
        }
        own[:href] = @href if @href
        own[:"aria-expanded"] = "true" if items?

        content_tag(@href ? :a : :span, safe_join([ marker, tag.span(@label, class: "min-w-0 wrap-anywhere") ]), **merge_html_attrs(own, @html_attrs))
      end

      def group(inside)
        tag.ul(inside, role: "group", class: GROUP,
          data: { tree_target: "group", start: ("closed" unless starts_open?) })
      end

      # An item with nothing inside leaves the same space, so the labels line up.
      def marker
        tag.span(items? ? chevron : nil, "aria-hidden": "true", data: { tree_target: ("toggle" if items?) },
          class: "inline-flex size-11 shrink-0 items-center justify-center -mx-2")
      end

      def chevron
        tag.svg(tag.path(d: "m9 18 6-6-6-6"),
          xmlns: "http://www.w3.org/2000/svg", viewBox: "0 0 24 24", fill: "none", stroke: "currentColor",
          "stroke-width": "2", "stroke-linecap": "round", "stroke-linejoin": "round", class: CHEVRON)
      end
    end
  end
end
