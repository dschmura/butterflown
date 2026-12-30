class Memory
  # When a memory happened, as exactly as its author knows: a day, a month, a season or a year, perhaps only
  # around then. Kept as one short text in the Extended Date/Time Format. See /docs/developer/memories.
  class Moment
    include ActiveModel::Model
    include ActiveModel::Attributes

    # The format's own numbers for seasons, which follow the twelve months.
    SEASONS = { "spring" => "21", "summer" => "22", "autumn" => "23", "winter" => "24" }.freeze
    # The month each season is put in order by; the format counts winter last.
    SEASON_MONTHS = { "spring" => 3, "summer" => 6, "autumn" => 9, "winter" => 12 }.freeze
    MONTHS = (1..12).map(&:to_s).freeze
    KEPT_AS = /\A(?<year>\d{4})(-(?<part>\d{2})(-(?<day>\d{2}))?)?(?<around>~)?\z/

    attribute :year, :string
    # A month's number or a season's name. Only a month can have a day.
    attribute :part, :string
    attribute :day, :string
    attribute :around, :boolean, default: false

    validate :year_in_four_digits
    validate :day_on_the_calendar, if: -> { errors.empty? && by_day? }
    validate :already_happened, if: -> { errors.empty? }

    def self.parse(text)
      kept = KEPT_AS.match(text.to_s) or return new

      new(year: kept[:year], part: SEASONS.key(kept[:part]) || kept[:part]&.to_i&.to_s, day: kept[:day]&.to_i&.to_s, around: kept[:around].present?)
    end

    def self.year_in(text) = KEPT_AS.match(text.to_s)&.[](:year)&.to_i

    def self.month_name(number) = I18n.l(Date.new(2000, number, 1), format: "%B")

    def year=(value)
      super(value.to_s.strip.presence)
    end

    def part=(value)
      super(value.to_s.presence_in(MONTHS + SEASONS.keys))
    end

    def day=(value)
      super(value.to_s.strip.presence)
    end

    def blank? = year.blank? && part.nil?

    # A month or season left open leaves the year.
    def to_edtf
      return if blank?
      return date.iso8601 if by_day?

      "#{[ year, SEASONS[part] || part&.rjust(2, "0") ].compact.join("-")}#{"~" if around}"
    end

    # Its month and day, for putting a year's dates in order: what isn't known comes before what is.
    def place_in_year
      [ SEASON_MONTHS[part] || part.to_i, by_day? ? day.to_i : 0 ]
    end

    def to_s
      return "" if blank?
      return I18n.l(date, format: :long) if by_day?

      around ? I18n.t("memories.moment.around", date: name(I18n.t("memories.moment.seasons_within"))) : name(I18n.t("memories.moment.seasons"))
    end

    private

    def by_day? = day.present? && MONTHS.include?(part)

    def date = Date.new(year.to_i, part.to_i, day.to_i)

    def name(seasons)
      return year if part.nil?

      period = SEASONS.key?(part) ? seasons.fetch(part.to_sym) : self.class.month_name(part.to_i)
      I18n.t("memories.moment.within", period: period, year: year)
    end

    def day_on_the_calendar
      errors.add(:day, :not_a_day) unless day.match?(/\A[1-9]\d?\z/) && Date.valid_date?(year.to_i, part.to_i, day.to_i)
    end

    def year_in_four_digits
      return errors.add(:year, :blank) if year.nil? && part
      return if year.nil?

      errors.add(:year, :not_a_year) unless year.match?(/\A[1-9]\d{3}\z/)
    end

    # A day's grace, for an author whose today has started before the server's. A season counts from its year.
    def already_happened
      return if blank?

      starts = by_day? ? date : Date.new(year.to_i, MONTHS.include?(part) ? part.to_i : 1, 1)
      errors.add(by_day? ? :day : :year, :not_yet) if starts > Date.current + 1
    end
  end
end
