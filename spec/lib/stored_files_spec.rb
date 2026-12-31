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

  describe ".app_room_for?" do
    def limit_app(bytes) = allow(described_class.config).to receive(:app_storage).and_return(bytes)

    def keep(bytes) = ActiveStorage::Blob.create_before_direct_upload!(filename: "kept", byte_size: bytes, checksum: "unread")

    it "has room up to the limit, counting every file the app keeps, and not a byte past it" do
      keep(60)
      limit_app(100)

      expect([ described_class.app_room_for?(40), described_class.app_room_for?(41) ]).to eq([ true, false ])
    end

    it "has room for anything as shipped" do
      expect(described_class.app_room_for?(1.petabyte)).to be(true)
    end

    it "reports a full app to its operator once a day, not at each refusal" do
      allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
      allow(Rails.error).to receive(:report)
      limit_app(1)

      3.times { described_class.app_room_for?(2) }
      refusal = an_instance_of(described_class::AppStorageFull).and(have_attributes(message: "no room for 2 bytes: 0 of app_storage's 1 are used"))
      expect(Rails.error).to have_received(:report).with(refusal, hash_including(handled: true)).once

      travel_to(25.hours.from_now) { described_class.app_room_for?(2) }
      expect(Rails.error).to have_received(:report).twice
    end
  end
end
