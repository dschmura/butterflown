require "rails_helper"

RSpec.describe Workspace, type: :model do
  describe "#file_limit" do
    it "answers every ceiling of the app when the workspace sets nothing" do
      workspace = build(:workspace, file_limits: {})

      expect(workspace.file_limit(:image, :size)).to eq(StoredFiles.config.image[:size])
      expect(workspace.file_limit(:image, :pixels)).to eq(StoredFiles.config.image[:pixels])
      expect(workspace.file_limit(:svg, :size)).to eq(StoredFiles.config.svg[:size])
      expect(workspace.file_limit(:pdf, :size)).to eq(StoredFiles.config.pdf[:size])
    end

    it "falls back to the app's ceiling and logs a warning, naming the workspace and key, for a stored value that is not an integer" do
      workspace = create(:workspace)
      workspace.update_column(:file_limits, { "image" => { "size" => "1000" } })
      allow(Rails.logger).to receive(:warn)

      limit = workspace.file_limit(:image, :size)

      expect(limit).to eq(StoredFiles.config.image[:size])
      expect(Rails.logger).to have_received(:warn).with(a_string_including("workspace #{workspace.id}", "image", "size"))
    end

    it "keeps a file type on when its stored enabled flag is the string \"false\", which only false turns off" do
      workspace = create(:workspace)
      workspace.update_column(:file_limits, { "image" => { "enabled" => "false" } })

      expect(workspace.file_limit(:image, :size)).to eq(StoredFiles.config.image[:size])
    end

    it "lowers a ceiling" do
      workspace = build(:workspace, file_limits: { "pdf" => { "size" => 1.megabyte } })

      expect(workspace.file_limit(:pdf, :size)).to eq(1.megabyte)
      expect(workspace.file_limit(:image, :size)).to eq(StoredFiles.config.image[:size])
    end

    it "reads limits saved as JSON, whose keys are strings" do
      workspace = create(:workspace, file_limits: { pdf: { size: 2.megabytes } })

      expect(workspace.reload.file_limit(:pdf, :size)).to eq(2.megabytes)
    end

    it "answers the app's ceiling when a saved value has since fallen above it" do
      ceiling = StoredFiles.config.pdf[:size]
      workspace = build(:workspace, file_limits: { "pdf" => { "size" => ceiling + 1 } })

      expect(workspace.file_limit(:pdf, :size)).to eq(ceiling)
    end

    it "reads limits assigned with symbol keys before they are saved" do
      workspace = build(:workspace, file_limits: { pdf: { size: 2.megabytes }, image: { enabled: false } })

      expect(workspace.file_limit(:pdf, :size)).to eq(2.megabytes)
      expect(workspace.file_limit(:image, :size)).to be(false)
    end

    it "answers the ceiling when a file type's value is not a hash" do
      workspace = build(:workspace, file_limits: { "pdf" => 1 })

      expect(workspace.file_limit(:pdf, :size)).to eq(StoredFiles.config.pdf[:size])
    end

    it "raises for a file type or key the app does not have, since the answer is an integer or false" do
      workspace = build(:workspace, file_limits: {})

      expect { workspace.file_limit(:pdf, :bogus) }.to raise_error(ArgumentError)
      expect { workspace.file_limit(:pdf, :enabled) }.to raise_error(ArgumentError)
      expect { workspace.file_limit(:hologram, :size) }.to raise_error(ArgumentError)
    end

    it "turns a file type off" do
      workspace = build(:workspace, file_limits: { "pdf" => { "enabled" => false } })

      expect(workspace.file_limit(:pdf, :size)).to be(false)
      expect(workspace.file_limit(:image, :size)).to eq(StoredFiles.config.image[:size])
    end

    it "answers false for a file type the app turned off, though the workspace sets nothing for it" do
      workspace = build(:workspace, file_limits: {})
      video_off = StoredFiles.config.deep_dup.tap { it.video.enabled = false }
      allow(StoredFiles).to receive(:config).and_return(video_off)

      expect(workspace.file_limit(:video, :size)).to be(false)
      expect(workspace.file_limit(:video, :seconds)).to be(false)
    end

    it "answers false for a file type a fork's own config/stored_files.yml has no section for" do
      workspace = build(:workspace, file_limits: {})
      allow(Rails.application).to receive(:config_for).with(:stored_files).and_return(Rails.application.config_for(:stored_files).except(:audio, :video, :caption))
      allow(StoredFiles).to receive(:config).and_return(StoredFiles.load_config)

      expect(%i[audio video caption].map { workspace.file_limit(it, :size) }).to eq([ false, false, false ])
      expect(workspace.file_limit(:pdf, :size)).to eq(StoredFiles.config.pdf[:size])
    end

    it "answers a file type's limits again once the app turns it on, from what the workspace kept" do
      workspace = build(:workspace, file_limits: { "video" => { "size" => 5.megabytes } })
      video_on = StoredFiles.config.deep_dup.tap { it.video.enabled = true }
      allow(StoredFiles).to receive(:config).and_return(video_on)

      expect(workspace.file_limit(:video, :size)).to eq(5.megabytes)
    end

    it "turns audio, video and caption off like any file type" do
      workspace = build(:workspace, file_limits: %w[audio video caption].index_with { { "enabled" => false } })

      expect(%i[audio video caption].map { workspace.file_limit(it, :size) }).to eq([ false, false, false ])
      expect(workspace).to be_valid
    end

    it "leaves the other file types on when audio is turned off" do
      workspace = build(:workspace, file_limits: { "audio" => { "enabled" => false } })

      expect(workspace.file_limit(:pdf, :size)).to eq(StoredFiles.config.pdf[:size])
    end

    it "keeps a file type on when it is switched on explicitly" do
      workspace = build(:workspace, file_limits: { "pdf" => { "enabled" => true } })

      expect(workspace.file_limit(:pdf, :size)).to eq(StoredFiles.config.pdf[:size])
    end
  end

  it "answers false for a file type whose section is a heading with nothing under it" do
    workspace = create(:workspace)
    sections = Rails.application.config_for(:stored_files).merge(audio: nil)
    allow(Rails.application).to receive(:config_for).with(:stored_files).and_return(sections)
    allow(StoredFiles).to receive(:config).and_return(StoredFiles.load_config)

    expect(workspace.file_limit(:audio, :size)).to be(false)
  end

  describe "file_limits validation" do
    it "does not check what is stored for a file type the app turned off, so a hidden row cannot block a save" do
      video_off = StoredFiles.config.deep_dup.tap { it.video.enabled = false }
      allow(StoredFiles).to receive(:config).and_return(video_off)
      workspace = create(:workspace)
      workspace.update_column(:file_limits, { "video" => { "size" => StoredFiles.config.video[:size] + 1 } })
      workspace.file_limits = workspace.file_limits.merge("pdf" => { "size" => 1.megabyte })

      expect(workspace).to be_valid
    end

    it "accepts an empty hash, a lowered value and a file type turned off" do
      workspace = build(:workspace, file_limits: { "image" => { "size" => 1 }, "pdf" => { "enabled" => false } })

      expect(workspace).to be_valid
      expect(build(:workspace, file_limits: {})).to be_valid
    end

    # The stub lowers the app's PDF ceiling below the 1 MB this workspace already saved.
    def workspace_under_a_fallen_ceiling
      workspace = create(:workspace, file_limits: { "pdf" => { "size" => 1.megabyte } })
      allow(StoredFiles).to receive(:config).and_return(ActiveSupport::OrderedOptions.new.merge(pdf: { size: 500 }))
      workspace
    end

    it "skips the ceiling check when the limits are unchanged, so a workspace saved under a ceiling that has since fallen can be renamed" do
      workspace = workspace_under_a_fallen_ceiling

      workspace.name = "A renamed workspace"

      expect(workspace).to be_valid
    end

    it "checks changed limits against the fallen ceiling" do
      workspace = workspace_under_a_fallen_ceiling

      workspace.file_limits = { "pdf" => { "size" => 501 } }

      expect(workspace).not_to be_valid
      expect(workspace.errors.details[:file_limits]).to eq([ { error: :above_ceiling, file_type: "pdf", key: "size", ceiling: 500 } ])
    end

    it "refuses a value above the app's ceiling" do
      ceiling = StoredFiles.config.pdf[:size]
      workspace = build(:workspace, file_limits: { "pdf" => { "size" => ceiling + 1 } })

      expect(workspace).not_to be_valid
      expect(workspace.errors.details[:file_limits]).to eq([ { error: :above_ceiling, file_type: "pdf", key: "size", ceiling: ceiling } ])
    end

    it "refuses a file type the app does not know" do
      workspace = build(:workspace, file_limits: { "hologram" => { "size" => 1 } })

      expect(workspace).not_to be_valid
      expect(workspace.errors.details[:file_limits]).to eq([ { error: :unknown_file_type, file_type: "hologram" } ])
    end

    it "refuses a key the file type does not have" do
      workspace = build(:workspace, file_limits: { "pdf" => { "pixels" => 1 } })

      expect(workspace).not_to be_valid
      expect(workspace.errors.details[:file_limits]).to eq([ { error: :unknown_key, file_type: "pdf", key: "pixels" } ])
    end

    it "refuses a value that is not a whole number" do
      workspace = build(:workspace, file_limits: { "pdf" => { "size" => "big" }, "image" => { "size" => 1.5 } })

      expect(workspace).not_to be_valid
      expect(workspace.errors.details[:file_limits]).to eq([
        { error: :not_an_integer, file_type: "pdf", key: "size" },
        { error: :not_an_integer, file_type: "image", key: "size" }
      ])
    end

    it "refuses a value below 1" do
      workspace = build(:workspace, file_limits: { "pdf" => { "size" => 0 } })

      expect(workspace).not_to be_valid
      expect(workspace.errors.details[:file_limits]).to eq([ { error: :below_minimum, file_type: "pdf", key: "size" } ])
    end

    it "refuses an enabled flag that is not true or false" do
      workspace = build(:workspace, file_limits: { "pdf" => { "enabled" => "no" } })

      expect(workspace).not_to be_valid
      expect(workspace.errors.details[:file_limits]).to eq([ { error: :not_a_boolean, file_type: "pdf" } ])
    end

    it "refuses limits that are not a hash of hashes" do
      expect(build(:workspace, file_limits: [ 1 ])).not_to be_valid
      expect(build(:workspace, file_limits: { "pdf" => 1 })).not_to be_valid
    end
  end

  describe "file_limits messages" do
    it "words each refusal as a sentence an admin can read, without the attribute's name" do
      pdf_size, pixels, longest_side = StoredFiles.config.pdf[:size], StoredFiles.config.image.pixels, StoredFiles.config.image.longest_side
      messages = {
        { "pdf" => { "size" => pdf_size + 1 } } => "PDFs can be at most #{ActiveSupport::NumberHelper.number_to_human_size(pdf_size)}.",
        { "image" => { "pixels" => pixels + 1 } } => "Images can be at most #{ActiveSupport::NumberHelper.number_to_delimited(pixels)} pixels.",
        { "image" => { "longest_side" => longest_side + 1 } } =>
          "Images can be at most #{ActiveSupport::NumberHelper.number_to_delimited(longest_side)} pixels on the longest side.",
        { "image" => { "size" => 0 } } => "Images: the file size must be more than zero.",
        { "svg" => { "size" => "big" } } => "SVG images: the file size must be a number like 2 or 0.5.",
        { "pdf" => { "pixels" => 1 } } => "PDFs have no pixel count limit.",
        { "hologram" => { "size" => 1 } } => "\"hologram\" isn't a file type we keep.",
        { "pdf" => { "enabled" => "no" } } => "PDFs: choose whether they are accepted or not.",
        { "pdf" => 1 } => "File limits must be set per file type."
      }

      rendered = messages.keys.map { |limits| build(:workspace, file_limits: limits).tap(&:valid?).errors.messages_for(:file_limits) }

      expect(rendered).to eq(messages.values.map { |message| [ message ] })
    end

    it "has a label and a ceiling wording for every file type and limit the app configures" do
      limits = StoredFiles.config.select { |_, value| value.is_a?(Hash) }.transform_values { it.except(:enabled) }

      expect(limits.keys.reject { |file_type| I18n.exists?("stored_files.limits.file_types.#{file_type}") }).to eq([])
      expect(limits.values.flat_map(&:keys).uniq.reject { |key| I18n.exists?("stored_files.limits.keys.#{key}") }).to eq([])
      expect(limits.values.flat_map(&:keys).uniq.reject { |key| key == :size || I18n.exists?("stored_files.limits.values.#{key}") }).to eq([])
    end
  end
end
