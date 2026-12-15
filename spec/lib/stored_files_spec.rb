require "rails_helper"

RSpec.describe StoredFiles do
  it "reads every file type's limits as positive whole numbers, the size through [:size]" do
    config = described_class.config

    limits = [ config.image[:size], config.image.pixels, config.image.longest_side, config.svg[:size], config.pdf[:size] ]

    expect(limits).to all(be_an(Integer).and(be_positive))
  end

  it "answers the largest file type's size, whichever type a fork raised" do
    config = described_class.config.deep_dup.tap { it.image[:size] = it.pdf[:size] + 1 }
    allow(described_class).to receive(:config).and_return(config)

    expect(described_class.largest_size).to eq(config.image[:size])
  end

  it "reads the sweep's grace period as a duration" do
    expect(described_class.config.sweep_after).to be_a(ActiveSupport::Duration).and be_positive
  end
end
