# frozen_string_literal: true

module UI
  # A fixed-position stack of ephemeral, auto-dismissing toast notifications (Sonner-style).
  # Usage, options and the accessibility contract: docs/components/toaster.md in the
  # modelrails_ui gem (`bundle show modelrails_ui`); live examples in Lookbook.
  class ToasterComponent < ApplicationComponent
    POSITIONS = {
      bottom_right: "fixed bottom-4 right-4",
      bottom_left: "fixed bottom-4 left-4",
      bottom_center: "fixed bottom-4 left-1/2 -translate-x-1/2",
      top_right: "fixed top-4 right-4",
      top_left: "fixed top-4 left-4",
      top_center: "fixed top-4 left-1/2 -translate-x-1/2"
    }.freeze

    CONTAINER_CLS = "z-50 flex flex-col gap-2 w-80 pointer-events-none"

    renders_many :toasts, "UI::ToasterComponent::ToastComponent"

    # position: corner to anchor the stack (default: :bottom_right)
    # label:    region accessible name (i18n; defaults to "Notifications")
    def initialize(position: :bottom_right, label: nil, **html_attrs)
      @position = position.to_sym
      @region_label = label
      @extra_class = html_attrs.delete(:class)
      # Merge the caller's `data:` with the component's own so a passed-through
      # data attribute isn't clobbered by the controller/action wiring (and vice versa).
      @caller_data = html_attrs.delete(:data) || {}
      @html_attrs = html_attrs
    end

    def call
      pos_cls = POSITIONS.fetch(@position, POSITIONS[:bottom_right])
      content_tag(:div,
        safe_join([ blank_toasts, *toasts ]),
        **@html_attrs,
        role: "status",
        "aria-live": "polite",
        "aria-label": region_label,
        class: cn(CONTAINER_CLS, pos_cls, @extra_class),
        data: {
          controller: "toaster",
          action: "toaster:add@window->toaster#add"
        }.merge(@caller_data))
    end

    private

    # What toaster_controller.js copies for a toast added in the browser.
    def blank_toasts
      safe_join(ToastComponent::SEVERITIES.keys.map do |severity|
        tag.template(render(ToastComponent.new(message: "", title: "", severity: severity)),
          data: { toaster_target: "blank", severity: severity })
      end)
    end

    # t() is resolved at RENDER time (here, not in initialize — no view context there).
    def region_label
      @region_label || I18n.t("modelrails_ui.toaster.label", default: [ :"ui.toaster.label", "Notifications" ])
    end

    class ToastComponent < ApplicationComponent
      # Each signal severity shares the tinted-surface treatment used by `alert` and
      # `banner` (`bg-<signal>-surface` + `border-<signal>-border` + `text-<signal>`).
      # Base signal tokens are TEXT colors, so the fill is the dedicated `-surface`
      # token — never a raw palette color (`border-green-500`, `text-amber-500`) and
      # never a solid signal fill or an opacity hack like `text-danger/90`.
      SEVERITIES = {
        default: {
          surface: "bg-surface-raised border-border text-text-body",
          close_hover: "hover:bg-surface-sunken",
          icon: nil
        },
        info: {
          surface: "bg-info-surface border-info-border text-info",
          close_hover: "hover:bg-info-hover",
          icon: "M13 16h-1v-4h-1m1-4h.01M21 12a9 9 0 1 1-18 0 9 9 0 0 1 18 0z"
        },
        success: {
          surface: "bg-success-surface border-success-border text-success",
          close_hover: "hover:bg-success-hover",
          icon: "M9 12l2 2 4-4m6 2a9 9 0 1 1-18 0 9 9 0 0 1 18 0z"
        },
        warning: {
          surface: "bg-warning-surface border-warning-border text-warning",
          close_hover: "hover:bg-warning-hover",
          icon: "M12 9v4m0 4h.01M10.29 3.86L1.82 18a2 2 0 0 0 1.71 3h16.94a2 2 0 0 0 1.71-3L13.71 3.86a2 2 0 0 0-3.42 0z"
        },
        danger: {
          surface: "bg-danger-surface border-danger-border text-danger",
          close_hover: "hover:bg-danger-hover",
          icon: "M10 14l2-2m0 0l2-2m-2 2l-2-2m2 2l2 2m7-2a9 9 0 1 1-18 0 9 9 0 0 1 18 0z"
        }
      }.freeze

      # Flash keys an app can pass as they are: Rails' own `alert`, and the usual `error`.
      FLASH_SEVERITIES = { error: :danger, alert: :warning }.freeze

      # Live-region urgency by severity: only `danger` interrupts (assertive); every
      # other severity announces politely.
      ROLES = { default: "status", info: "status", success: "status", warning: "status", danger: "alert" }.freeze
      LIVE  = { default: "polite", info: "polite", success: "polite", warning: "polite", danger: "assertive" }.freeze

      TOAST_CLS = "pointer-events-auto flex items-start gap-3 rounded-lg border " \
                  "px-4 py-3 shadow-lg " \
                  "transition-opacity motion-safe:transition-all duration-300 translate-y-2 opacity-0 " \
                  "data-[open=true]:translate-y-0 data-[open=true]:opacity-100"

      # The dismiss control is a 44px-min focusable <button> with an i18n accessible
      # name and the `focus-ring` utility (NEVER focus:ring-* — a box-shadow ring is
      # clipped by overflow:hidden ancestors and fails in forced-colors mode).
      # Tints, never fades: an opacity fade reads as DISABLED and, on a tinted
      # toast, drags the icon toward its own surface. The per-severity hover
      # lands beside each severity above; the icon is non-text, so 3:1 (#256).
      CLOSE_CLS = "ml-auto -mr-2 -mt-1.5 shrink-0 inline-flex size-11 items-center justify-center " \
                  "rounded-md text-current focus-ring motion-safe:transition"

      # message:  toast body (required)
      # title:    optional bold heading
      # severity: :default | :info | :success | :warning | :danger
      #           (and the flash keys :error → :danger, :alert → :warning)
      # duration: auto-dismiss in ms; 0 = no auto-dismiss (default: 4000)
      def initialize(message:, title: nil, severity: :default, duration: 4000, **html_attrs)
        refuse_variant(html_attrs[:variant]) if html_attrs.key?(:variant)
        @message = message
        @title = title
        @severity = resolve_severity(severity)
        @duration = duration.to_i
        @extra_class = html_attrs.delete(:class)
        # Merge the caller's `data:` with the component's own (target + duration param)
        # so a passed-through data attribute isn't clobbered, and vice versa.
        @caller_data = html_attrs.delete(:data) || {}
        @html_attrs = html_attrs
      end

      def call
        sev = SEVERITIES.fetch(@severity)
        content_tag(:div,
          **@html_attrs,
          role: ROLES.fetch(@severity),
          "aria-live": LIVE.fetch(@severity),
          "data-open": "false",
          class: cn(TOAST_CLS, sev[:surface], @extra_class),
          data: {
            toaster_target: "toast",
            toaster_duration_param: @duration
          }.merge(@caller_data)) do
          concat icon_svg(sev[:icon]) if sev[:icon]
          concat body
          concat close_btn
        end
      end

      private

      # Raises in production too. As an HTML attribute it would leave an error looking like any toast.
      def refuse_variant(given)
        severity = given.to_s == "destructive" ? :danger : given.to_s.to_sym
        if SEVERITIES.key?(severity) || FLASH_SEVERITIES.key?(severity)
          raise ArgumentError, "toaster: use severity: #{severity.inspect} instead of variant: #{given.to_sym.inspect}"
        end

        raise ArgumentError, "toaster: use severity: instead of variant: #{given.inspect}. Severities: #{SEVERITIES.keys.join(", ")}"
      end

      # An unknown severity raises, except in production, where it shows as the default toast.
      # The old name for `:danger` raises there too: a failure must not look like any other toast.
      def resolve_severity(severity)
        sev = severity.to_sym
        raise ArgumentError, "toaster: use severity: :danger instead of severity: :destructive" if sev == :destructive

        sev = FLASH_SEVERITIES.fetch(sev, sev)
        return sev if SEVERITIES.key?(sev)

        unless defined?(Rails) && Rails.respond_to?(:env) && Rails.env.production?
          raise ArgumentError,
            "UI::ToasterComponent::ToastComponent: unknown severity #{sev.inspect}. " \
            "Expected one of: #{SEVERITIES.keys.join(", ")} (or a flash key: error, alert)."
        end

        :default
      end

      def body
        content_tag(:div, class: "flex-1 min-w-0") do
          concat content_tag(:p, @title, class: "mb-0.5 text-sm font-semibold leading-tight", data: { slot: "title" }) if @title
          concat content_tag(:p, @message, class: "text-sm leading-snug", data: { slot: "description" })
        end
      end

      def close_btn
        content_tag(:button, dismiss_icon,
          type: "button",
          "aria-label": I18n.t("modelrails_ui.toaster.dismiss", default: [ :"ui.toaster.dismiss", "Dismiss" ]),
          class: cn(CLOSE_CLS, SEVERITIES.fetch(@severity)[:close_hover]),
          data: { action: "click->toaster#dismiss" })
      end

      def dismiss_icon
        content_tag(:svg,
          content_tag(:path, nil, d: "M18 6 6 18M6 6l12 12",
            "stroke-linecap": "round", "stroke-linejoin": "round"),
          xmlns: "http://www.w3.org/2000/svg", viewBox: "0 0 24 24",
          fill: "none", stroke: "currentColor", "stroke-width": "2",
          class: "size-3.5", "aria-hidden": "true")
      end

      def icon_svg(path)
        content_tag(:svg,
          content_tag(:path, nil, d: path,
            "stroke-linecap": "round", "stroke-linejoin": "round"),
          xmlns: "http://www.w3.org/2000/svg", viewBox: "0 0 24 24",
          fill: "none", stroke: "currentColor", "stroke-width": "2",
          class: "mt-0.5 size-4 shrink-0 text-current",
          "aria-hidden": "true")
      end
    end
  end
end
