# frozen_string_literal: true

module UI
  # A single-month date grid: a prev/next month header over a 6×7 grid of day buttons.
  # Usage, options and the accessibility contract: docs/components/calendar.md in the
  # modelrails_ui gem (`bundle show modelrails_ui`); live examples in Lookbook.

  class CalendarComponent < ApplicationComponent
    CONTAINER  = "w-fit rounded-lg border border-border bg-surface-overlay p-4 text-sm shadow"
    HEADER_CLS = "mb-3 flex items-center justify-between"
    MONTH_CLS  = "font-medium text-text-heading"
    # 44px AAA target; the offset outline (focus-ring) survives overflow:hidden
    # ancestors and forced-colors mode, where a box-shadow ring is clipped.
    NAV_BTN    = "inline-flex size-11 items-center justify-center rounded-md focus-ring " \
                 "text-text-muted hover:bg-surface-sunken hover:text-text-heading motion-safe:transition"
    GRID_CLS   = "grid grid-cols-7 gap-px"
    ROW_CLS    = "contents"
    DOW_CLS    = "py-1.5 text-center text-xs text-text-muted font-medium"
    CELL_CLS   = "contents"
    DAY_BASE   = "h-11 w-11 rounded-md text-center text-sm transition-colors focus-ring"
    DAY_NORMAL = "hover:bg-surface-sunken hover:text-text-heading"
    # Every day carries all of these, switched by data attributes and disabled:
    # the controller moves dates between buttons and updates only those.
    DAY_TODAY  = "data-[today=true]:font-semibold data-[today=true]:ring-1 data-[today=true]:ring-border " \
                 "data-[state=off]:data-[outside=false]:data-[today=true]:text-text-heading"
    DAY_SEL    = "data-[state=on]:bg-interactive data-[state=on]:text-text-on-interactive " \
                 "data-[state=on]:hover:bg-interactive-hover data-[state=on]:hover:text-text-on-interactive"
    DAY_MUTED  = "data-[state=off]:data-[outside=true]:text-text-muted " \
                 "data-[state=off]:data-[outside=true]:hover:text-text-heading"
    DAY_DISABLED = "disabled:pointer-events-none disabled:opacity-30"

    CHEVRON_L = "m15 18-6-6 6-6"
    CHEVRON_R = "m9 18 6-6-6-6"

    # Weekday columns keyed by where the week begins. The `:title` is the full
    # localized day name (the `<abbr>`'s accessible expansion); `:abbr` is the
    # visible two-letter label. Index follows Date#wday (0 = Sunday).
    WEEKDAY_STARTS = { sunday: 0, monday: 1 }.freeze

    def initialize(selected: nil, month: nil, name: nil, min: nil, max: nil,
                   weekday_start: :sunday, **html_attrs)
      @selected = selected&.to_date
      @month    = (month || Date.today).beginning_of_month
      @name     = name
      @min      = min&.to_date
      @max      = max&.to_date

      # Fail loud: an unknown weekday_start would silently mis-order the columns
      # (a correctness bug a caller can't see), so reject it rather than coerce.
      @week_offset = WEEKDAY_STARTS.fetch(weekday_start) do
        raise ArgumentError,
          "UI::CalendarComponent: unknown weekday_start #{weekday_start.inspect} " \
          "(allowed: #{WEEKDAY_STARTS.keys.map(&:inspect).join(', ')})"
      end

      @extra_class = html_attrs.delete(:class)
      # Merge our controller wiring with any caller-supplied `data:` so a passed
      # `data:` hash doesn't clobber `data-controller`/`calendar_month_value`.
      @html_data  = html_attrs.delete(:data) || {}
      @html_attrs = html_attrs
    end

    def call
      content_tag(:div,
        class: cn(CONTAINER, @extra_class),
        data: controller_data.merge(@html_data),
        **@html_attrs) do
        concat hidden_input if @name
        concat header_row
        concat month_grid
      end
    end

    private

    def controller_data
      {
        controller: "calendar",
        calendar_month_value: @month.iso8601,
        calendar_min_value: @min&.iso8601,
        calendar_max_value: @max&.iso8601,
        calendar_week_start_value: (@week_offset unless @week_offset.zero?),
        selected: @selected&.iso8601
      }.compact
    end

    def hidden_input
      tag.input(type: "hidden", name: @name, value: @selected&.iso8601)
    end

    def header_row
      content_tag(:div, class: HEADER_CLS) do
        concat nav_btn(CHEVRON_L,
          I18n.t("modelrails_ui.calendar.prev_month", default: "Previous month"),
          "click->calendar#prevMonth")
        concat content_tag(:span, @month.strftime("%B %Y"), class: MONTH_CLS,
          data: { calendar_target: "monthLabel" })
        concat nav_btn(CHEVRON_R,
          I18n.t("modelrails_ui.calendar.next_month", default: "Next month"),
          "click->calendar#nextMonth")
      end
    end

    def nav_btn(path, label, action)
      content_tag(:button, type: "button", class: NAV_BTN,
        "aria-label": label, data: { action: action }) { chevron(path) }
    end

    # The whole month is one grid widget; its accessible name is the month/year
    # caption so a screen reader announces "June 2026 grid" on entry.
    def month_grid
      content_tag(:div,
        role: "grid",
        "aria-label": @month.strftime("%B %Y"),
        class: GRID_CLS,
        data: { calendar_target: "grid" }) do
        concat day_of_week_row
        concat safe_join(weeks.map { |week| week_row(week) })
      end
    end

    def day_of_week_row
      content_tag(:div, role: "row", class: ROW_CLS) do
        safe_join(weekday_headers.map { |day|
          content_tag(:div, role: "columnheader", class: DOW_CLS) do
            content_tag(:abbr, day[:abbr], title: day[:title], class: "no-underline")
          end
        })
      end
    end

    def week_row(week)
      content_tag(:div, role: "row", class: ROW_CLS) do
        safe_join(week.map { |date| day_cell(date) })
      end
    end

    def day_cell(date)
      selected = @selected && date == @selected
      content_tag(:div,
        role: "gridcell",
        class: CELL_CLS,
        "aria-selected": selected.to_s) do
        day_button(date, selected)
      end
    end

    def day_button(date, selected)
      outside  = date.month != @month.month
      is_today = date == Date.today

      content_tag(:button,
        date.day.to_s,
        type: "button",
        class: cn(DAY_BASE, DAY_NORMAL, DAY_TODAY, DAY_SEL, DAY_MUTED, DAY_DISABLED),
        # Full localized date is the button's accessible name; the bare day
        # number is not enough out of column/row context.
        "aria-label": I18n.t("modelrails_ui.calendar.day",
          default: date.strftime("%-d %B %Y"), date: date.strftime("%-d %B %Y")),
        "aria-pressed": selected.to_s,
        # Today/selected are announced via aria-current/aria-selected on the cell;
        # mark today here too so SR users hear it on the button itself.
        "aria-current": (is_today ? "date" : nil),
        # Roving tabindex: exactly the active day is tabbable; the rest are
        # reachable only via the controller's arrow-key handlers.
        tabindex: (date == roving_day ? "0" : "-1"),
        disabled: !allowed?(date),
        data: {
          state: selected ? "on" : "off",
          today: is_today.to_s,
          outside: outside.to_s,
          action: keyboard_actions,
          calendar_date_param: date.iso8601
        })
    end

    # Arrow/Home/End/PageUp/PageDown move focus across the grid; click/Enter/Space
    # select. The controller implements the roving-tabindex bookkeeping.
    def keyboard_actions
      "click->calendar#selectDay keydown->calendar#navigate"
    end

    def allowed?(date) = (@min.nil? || date >= @min) && (@max.nil? || date <= @max)

    # The one day in the tab order: the selected day, else today, else the month's first.
    # A disabled day can't take focus, so each must be allowed.
    def roving_day
      month = @month.all_month
      [ @selected, Date.today, *month ].compact.find { |date| month.cover?(date) && allowed?(date) } ||
        weeks.flatten.find { |date| allowed?(date) }
    end

    def weeks
      first = @month.beginning_of_month
      start = first - ((first.wday - @week_offset) % 7)
      (start..(start + 41)).to_a.each_slice(7).to_a
    end

    def weekday_headers
      base = Date.new(2026, 1, 4) # a Sunday — anchor for localized day names
      (0..6).map do |i|
        day = base + ((i + @week_offset) % 7)
        { abbr: day.strftime("%a")[0, 2], title: day.strftime("%A") }
      end
    end

    def chevron(path)
      content_tag(:svg,
        content_tag(:path, nil, d: path, "stroke-linecap": "round", "stroke-linejoin": "round"),
        xmlns: "http://www.w3.org/2000/svg", viewBox: "0 0 24 24",
        fill: "none", stroke: "currentColor", "stroke-width": "2",
        class: "size-4", "aria-hidden": "true")
    end
  end
end
