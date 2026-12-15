require "rails_helper"

RSpec.describe StoredFiles do
  it "caps images at 20 MB, 100 MP and 4096 px on the longest side" do
    image = described_class.config.image

    expect([ image[:size], image.pixels, image.longest_side ]).to eq([ 20.megabytes, 100_000_000, 4096 ])
  end

  it "caps SVG at 1 MB and PDF at 50 MB" do
    config = described_class.config

    expect([ config.svg[:size], config.pdf[:size] ]).to eq([ 1.megabyte, 50.megabytes ])
  end

  it "sweeps unclaimed files after two days" do
    expect(described_class.config.sweep_after).to be_a(ActiveSupport::Duration).and eq(2.days)
  end
end
