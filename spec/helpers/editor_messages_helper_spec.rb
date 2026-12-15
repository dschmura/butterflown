# frozen_string_literal: true

require "rails_helper"

RSpec.describe EditorMessagesHelper, type: :helper do
  # Whether recordings can be cleaned depends on the machine, so each example says it can.
  def editor_data_for(workspace)
    allow(StoredFile::MediaTools).to receive(:available?).and_return(true)
    helper.editor_messages_data(workspace)
  end

  it "states the audio limit and its words to the editor" do
    data = editor_data_for(create(:workspace))

    expect(data).to include(editor_messages_audio_limit_value: StoredFiles.config.audio[:size], editor_messages_audio_limit_label_value: "100 MB")
  end

  it "states a lowered audio limit" do
    workspace = create(:workspace, file_limits: { "audio" => { "size" => 2_000_000 } })

    expect(editor_data_for(workspace)).to include(editor_messages_audio_limit_value: 2_000_000)
  end

  it "states 0 when the workspace turned audio off" do
    workspace = create(:workspace, file_limits: { "audio" => { "enabled" => false } })

    expect(editor_data_for(workspace)).to include(editor_messages_audio_limit_value: 0)
  end

  def type_refusal(data) = data[:editor_messages_messages_value][:type_not_allowed]

  it "words the type refusal with every kind the workspace takes" do
    data = editor_data_for(create(:workspace))

    expect(type_refusal(data)).to eq("%{name} can't be added. Add an image, a PDF or a recording.")
  end

  it "leaves a recording out of the refusal when audio is off" do
    data = editor_data_for(create(:workspace, file_limits: { "audio" => { "enabled" => false } }))

    expect(type_refusal(data)).to eq("%{name} can't be added. Add an image or a PDF.")
  end

  it "leaves a PDF out of the refusal when PDFs are off" do
    data = editor_data_for(create(:workspace, file_limits: { "pdf" => { "enabled" => false } }))

    expect(type_refusal(data)).to eq("%{name} can't be added. Add an image or a recording.")
  end

  it "names only images when nothing else is on" do
    off = { "pdf" => { "enabled" => false }, "audio" => { "enabled" => false } }
    data = editor_data_for(create(:workspace, file_limits: off))

    expect(type_refusal(data)).to eq("%{name} can't be added. Add an image.")
  end

  it "names no kind when every one is off" do
    off = { "image" => { "enabled" => false }, "pdf" => { "enabled" => false }, "audio" => { "enabled" => false } }
    data = editor_data_for(create(:workspace, file_limits: off))

    expect(type_refusal(data)).to eq("%{name} can't be added.")
  end
end
