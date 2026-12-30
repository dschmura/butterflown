require "rails_helper"

# When a memory happened, as exactly as its author knows: a day, a month, a season or a year.
RSpec.describe Memory::Moment do
  def moment(**attrs) = described_class.new(attrs)

  {
    { year: "1987", part: "2", day: "14" } => [ "1987-02-14", "February 14, 1987" ],
    { year: "1987", part: "2" } => [ "1987-02", "February 1987" ],
    { year: "1987", part: "winter" } => [ "1987-24", "Winter 1987" ],
    { year: "1987", part: "autumn" } => [ "1987-23", "Fall 1987" ],
    { year: " 1987 " } => [ "1987", "1987" ],
    { year: "1987", part: "2", around: "1" } => [ "1987-02~", "Around February 1987" ],
    { year: "1987", part: "winter", around: "1" } => [ "1987-24~", "Around winter 1987" ],
    { year: "1987", around: "1" } => [ "1987~", "Around 1987" ]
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

  it "keeps no day but a month's, and nothing around about a day" do
    expect(moment(year: "1987", day: "14").to_edtf).to eq("1987")
    expect(moment(year: "1987", part: "winter", day: "14").to_edtf).to eq("1987-24")
    expect(moment(year: "1987", part: "2", day: "14", around: "1").to_edtf).to eq("1987-02-14")
  end

  it "is blank until something is given" do
    blanks = [ moment, moment(year: " ", part: "", day: "", around: "1"), moment(day: "14"), described_class.parse(nil), described_class.parse("nonsense") ]

    expect(blanks).to all(be_blank.and(be_valid))
    expect(blanks.map(&:to_edtf)).to all(be_nil)
  end

  it "asks for the year when only a month or a season is given" do
    [ moment(part: "2"), moment(part: "winter"), moment(part: "2", day: "14") ].each do |unfinished|
      expect(unfinished).not_to be_valid
      expect(unfinished.errors).to be_added(:year, :blank)
    end
  end

  it "refuses a year that isn't four digits, and a day that never was" do
    [ "87", "0019", "19888" ].each { |year| expect(moment(year: year, part: "2", day: "14").tap(&:valid?).errors).to be_added(:year, :not_a_year) }
    [ "31", "0", "-1", "14th", "soon" ].each { |day| expect(moment(year: "1987", part: "2", day: day).tap(&:valid?).errors).to be_added(:day, :not_a_day) }
  end

  it "refuses what hasn't happened yet, but not today" do
    travel_to(Time.zone.local(2026, 6, 15, 12)) do
      expect(moment(year: "2026", part: "6", day: "15")).to be_valid
      expect(moment(year: "2026", part: "6")).to be_valid
      expect(moment(year: "2026", part: "6", day: "20").tap(&:valid?).errors).to be_added(:day, :not_yet)
      expect(moment(year: "2026", part: "7").tap(&:valid?).errors).to be_added(:year, :not_yet)
      expect(moment(year: "2027").tap(&:valid?).errors).to be_added(:year, :not_yet)
    end
  end

  it "treats a choice the form never offers as the year alone" do
    [ "13", "0", "monsoon", "2nd" ].each { |part| expect(moment(part: part, year: "1987").to_edtf).to eq("1987") }
  end
end
