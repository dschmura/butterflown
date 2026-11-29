require "rails_helper"

RSpec.describe MemoriesHelper do
  describe "#credit_label" do
    it "reads a member's credit as their name" do
      expect(helper.credit_label(Memory::Credit.new(name: "Ana Ruiz", former_member: false))).to eq("Ana Ruiz")
    end

    it "marks someone who left as a former member, by name or without one" do
      expect(helper.credit_label(Memory::Credit.new(name: "Sam Whitfield", former_member: true)))
        .to eq(I18n.t("memories.credit.former_member_named", name: "Sam Whitfield"))
      expect(helper.credit_label(Memory::Credit.new(name: nil, former_member: true)))
        .to eq(I18n.t("memories.credit.former_member"))
    end

    it "credits an anonymous memory to a community member" do
      expect(helper.credit_label(Memory::Credit.new(name: nil, former_member: false))).to eq(I18n.t("memories.credit.anonymous"))
    end
  end

  describe "#posted_on" do
    it "dates a record in words, with the machine-readable time beside it" do
      travel_to Time.zone.local(1997, 5, 3, 9) do
        stamp = Nokogiri::HTML.fragment(helper.posted_on(build(:memory, created_at: Time.current))).at_css("time")

        expect(stamp.text).to eq("May 03, 1997")
        expect(stamp["datetime"]).to eq(Time.current.iso8601)
      end
    end
  end
end
