class Memory
  # When a memory happened, as exactly as its author knows: a day, a month, a season or a year, perhaps only
  # around then. Kept as one short text in the Extended Date/Time Format. See /docs/developer/memories.
  class Moment
    include ActiveModel::Model
    include ActiveModel::Attributes

    PRECISIONS = %w[day month season year].freeze
    # The format's own numbers for seasons, which follow the twelve months.
    SEASONS = { "spring" => "21", "summer" => "22", "autumn" => "23", "winter" => "24" }.freeze
    # The month each season is put in order by; the format counts winter last.
    SEASON_MONTHS = { "spring" => 3, "summer" => 6, "autumn" => 9, "winter" => 12 }.freeze
    KEPT_AS = /\A(?<year>\d{4})(-(?<part>\d{2})(-(?<day>\d{2}))?)?(?<around>~)?\z/

    attribute :precision, :string, default: "year"
    attribute :day, :string
    attribute :month, :string
    attribute :season, :string
    attribute :year, :string
    attribute :around, :boolean, default: false

    validate :day_on_the_calendar, if: -> { by_day? && day.present? }
    validate :year_in_four_digits, unless: :by_day?
    validate :already_happened, if: -> { errors.empty? }

    def self.parse(text)
      kept = KEPT_AS.match(text.to_s) or return new
      return new(precision: "day", day: text) if kept[:day]

      season = SEASONS.key(kept[:part])
      precision = season ? "season" : (kept[:part] ? "month" : "year")
      new(precision: precision, season: season, month: (kept[:part].to_i.to_s if precision == "month"),
        year: kept[:year], around: kept[:around].present?)
    end

    def self.year_in(text) = KEPT_AS.match(text.to_s)&.[](:year)&.to_i

    def self.month_name(number) = I18n.l(Date.new(2000, number, 1), format: "%B")

    def precision=(value)
      super(PRECISIONS.include?(value) ? value : "year")
    end

    def day=(value)
      super(value.to_s.strip.presence)
    end

    def year=(value)
      super(value.to_s.strip.presence)
    end

    def month=(value)
      super((1..12).cover?(value.to_i) ? value.to_i.to_s : nil)
    end

    def season=(value)
      super(SEASONS.key?(value) ? value : nil)
    end

    def blank? = by_day? ? day.blank? : year.blank? && part.nil?

    # A month or season left open leaves the year.
    def to_edtf
      return if blank?
      return day if by_day?

      "#{[ year, part ].compact.join('-')}#{'~' if around}"
    end

    # Its month and day, for putting a year's dates in order: what isn't known comes before what is.
    def place_in_year
      return Date.iso8601(day).then { |date| [ date.month, date.day ] } if by_day?

      [ (precision == "season" ? SEASON_MONTHS[season] : month.to_i) || 0, 0 ]
    end

    def to_s
      return "" if blank?
      return I18n.l(Date.iso8601(day), format: :long) if by_day?

      around ? I18n.t("memories.moment.around", date: name(I18n.t("memories.moment.seasons_within"))) : name(I18n.t("memories.moment.seasons"))
    end

    private

    def by_day? = precision == "day"

    # The month or season as it is kept, only when that is what the author chose to give.
    def part
      case precision
      when "month" then month&.rjust(2, "0")
      when "season" then SEASONS[season]
      end
    end

    def name(seasons)
      return year if part.nil?

      period = precision == "month" ? self.class.month_name(month.to_i) : seasons.fetch(season.to_sym)
      I18n.t("memories.moment.within", period: period, year: year)
    end

    def day_on_the_calendar
      errors.add(:day, :not_a_day) unless day.match?(/\A[1-9]\d{3}-\d{2}-\d{2}\z/) && Date.valid_date?(*day.split("-").map(&:to_i))
    end

    def year_in_four_digits
      return errors.add(:year, :blank) if year.nil? && part
      return if year.nil?

      errors.add(:year, :not_a_year) unless year.match?(/\A[1-9]\d{3}\z/)
    end

    # A day's grace, for an author whose today has started before the server's. A season counts from its year.
    def already_happened
      return if blank?

      starts = by_day? ? Date.iso8601(day) : Date.new(year.to_i, precision == "month" && month ? month.to_i : 1, 1)
      errors.add(by_day? ? :day : :year, :not_yet) if starts > Date.current + 1
    end
  end
end
