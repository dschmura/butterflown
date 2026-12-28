require "rails_helper"

RSpec.describe StoredFiles do
  it "reads every file type's numeric limits as positive whole numbers, the size through [:size]" do
    limits = described_class.config.values.grep(Hash).flat_map { |file_type| file_type.values.reject { [ true, false ].include?(it) } }

    expect(limits).to all(be_an(Integer).and(be_positive))
    expect(described_class.config.pdf[:size]).to be_an(Integer)
  end

  it "answers the largest file type's size, whichever type a fork raised" do
    config = described_class.config.deep_dup.tap { it.image[:size] = it.video[:size] + 1 }
    allow(described_class).to receive(:config).and_return(config)

    expect(described_class.largest_size).to eq(config.image[:size])
  end

  it "leaves a turned-off file type's size out of the largest" do
    config = described_class.config.deep_dup.tap { it.video.merge!(enabled: false, size: 900.megabytes) }
    allow(described_class).to receive(:config).and_return(config)

    expect(described_class.largest_size).to eq(config.audio[:size])
  end

  it "counts a file type's size once it is turned on" do
    config = described_class.config.deep_dup.tap { it.video[:enabled] = true }
    allow(described_class).to receive(:config).and_return(config)

    expect(described_class.largest_size).to eq(config.video[:size])
  end

  it "reads the sweep's grace period as a duration" do
    expect(described_class.config.sweep_after).to be_a(ActiveSupport::Duration).and be_positive
  end
end
