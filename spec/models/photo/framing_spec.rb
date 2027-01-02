require "rails_helper"

RSpec.describe Photo::Framing, type: :model do
  it "reads a turn and a crop from the text it is kept as, and writes the same text" do
    framing = described_class.parse("90 1000 2000 5000 2500")

    expect(framing.turn).to eq(90)
    expect(framing.to_s).to eq("90 1000 2000 5000 2500")
  end

  it "reads nothing from a photo left as it is" do
    expect([ nil, "", "0 0 0 10000 10000" ].map { |text| described_class.parse(text) }).to all(be_nil)
  end

  it "takes only quarter turns, and a part inside the photo that is large enough to see" do
    refused = [ "45 0 0 10000 10000", "90 6000 0 5000 10000", "0 0 9900 10000 200", "0 0 0 400 10000", "0 0 0 10000", "0 -1 0 500 500", "0 0 0 1e4 9", "0 0 0 9000 9000\n0" ]

    expect(refused.map { |text| described_class.valid?(text) }).to all(be(false))
    expect([ nil, "", "270 0 0 10000 10000", "0 2500 2500 5000 5000" ].map { |text| described_class.valid?(text) }).to all(be(true))
  end

  it "gives the crop in pixels of the turned photo" do
    expect(described_class.parse("0 2500 5000 5000 5000").cuts(width: 400, height: 200)).to eq(crop: [ 100, 100, 200, 100 ])
    expect(described_class.parse("90 0 5000 10000 5000").cuts(width: 400, height: 200)).to eq(rotate: 90, crop: [ 0, 200, 200, 200 ])
  end

  it "leaves the edges alone when a photo is only turned" do
    expect(described_class.parse("180 0 0 10000 10000").cuts(width: 400, height: 200)).to eq(rotate: 180)
  end

  it "never asks for a pixel outside a tiny photo" do
    left, top, width, height = described_class.parse("0 9500 9500 500 500").cuts(width: 3, height: 3)[:crop]

    expect([ left + width, top + height ]).to all(be <= 3)
    expect([ width, height ]).to all(be_positive)
  end
end
