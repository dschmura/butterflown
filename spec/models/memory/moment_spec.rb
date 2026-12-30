require "rails_helper"

# When a memory happened, as exactly as its author knows: a day, a month, a season or a year.
RSpec.describe Memory::Moment do
  def moment(**attrs) = described_class.new(attrs)

  {
    { precision: "day", day: "1987-02-14" } => [ "1987-02-14", "February 14, 1987" ],
    { precision: "month", month: "2", year: "1987" } => [ "1987-02", "February 1987" ],
    { precision: "season", season: "winter", year: "1987" } => [ "1987-24", "Winter 1987" ],
    { precision: "season", season: "autumn", year: "1987" } => [ "1987-23", "Fall 1987" ],
    { precision: "year", year: " 1987 " } => [ "1987", "1987" ],
    { precision: "month", month: "2", year: "1987", around: "1" } => [ "1987-02~", "Around February 1987" ],
    { precision: "season", season: "winter", year: "1987", around: "1" } => [ "1987-24~", "Around winter 1987" ],
    { precision: "year", year: "1987", around: "1" } => [ "1987~", "Around 1987" ]
  }.each do |given, (stored, read)|
    it "keeps #{read} as #{stored}, and reads it back the same" do
      typed = moment(**given)

      kept = described_class.parse(typed.to_edtf)

      expect(typed).to be_valid
      expect(typed.to_edtf).to eq(stored)
      expect(typed.to_s).to eq(read)
      expect(kept.to_s).to eq(read)
      expect(kept.to_edtf).to eq(stored)
    end
  end

  it "takes a year alone when the month or season was left open" do
    expect(moment(precision: "month", year: "1987").to_edtf).to eq("1987")
    expect(moment(precision: "season", year: "1987").to_edtf).to eq("1987")
  end

  it "is blank until something is given, whatever precision is picked" do
    blanks = [ moment, moment(precision: "day"), moment(precision: "season", year: " ", around: "1"), moment(precision: "year", day: "1987-02-14"),
               described_class.parse(nil), described_class.parse("nonsense") ]

    expect(blanks).to all(be_blank.and(be_valid))
    expect(blanks.map(&:to_edtf)).to all(be_nil)
  end

  it "asks for the year when only a month or a season is given" do
    [ moment(precision: "month", month: "2"), moment(precision: "season", season: "winter") ].each do |unfinished|
      expect(unfinished).not_to be_valid
      expect(unfinished.errors).to be_added(:year, :blank)
    end
  end

  it "refuses a year that isn't four digits, and a day that never was" do
    expect(moment(precision: "year", year: "87")).to have_attributes(valid?: false)
    expect(moment(precision: "year", year: "87").tap(&:valid?).errors).to be_added(:year, :not_a_year)
    expect(moment(precision: "day", day: "1987-02-31").tap(&:valid?).errors).to be_added(:day, :not_a_day)
    expect(moment(precision: "day", day: "0019-05-02").tap(&:valid?).errors).to be_added(:day, :not_a_day)
  end

  it "refuses what hasn't happened yet, but not today" do
    travel_to(Time.zone.local(2026, 6, 15, 12)) do
      expect(moment(precision: "day", day: "2026-06-15")).to be_valid
      expect(moment(precision: "month", month: "6", year: "2026")).to be_valid
      expect(moment(precision: "day", day: "2026-06-20").tap(&:valid?).errors).to be_added(:day, :not_yet)
      expect(moment(precision: "month", month: "7", year: "2026").tap(&:valid?).errors).to be_added(:year, :not_yet)
      expect(moment(precision: "year", year: "2027").tap(&:valid?).errors).to be_added(:year, :not_yet)
    end
  end

  it "treats a choice the form never offers as the year alone" do
    expect(moment(precision: "century", year: "1987").to_edtf).to eq("1987")
    expect(moment(precision: "month", month: "13", year: "1987").to_edtf).to eq("1987")
    expect(moment(precision: "season", season: "monsoon", year: "1987").to_edtf).to eq("1987")
  end
end
