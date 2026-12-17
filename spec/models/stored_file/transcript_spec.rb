require "rails_helper"

RSpec.describe "StoredFile transcripts", type: :model do
  include ActiveJob::TestHelper

  def recording(kind: "audio", **attributes) = create(:stored_file, kind:, state: "ready", workspace: create(:workspace), **attributes)

  it "keeps a recording's transcript as rich text its owner writes, encrypted where it is stored" do
    interview = recording

    interview.write_transcript!("<p>Hello <strong>there</strong>.</p>", by: interview.uploader)

    expect(StoredFile.find(interview.id).transcript.to_plain_text).to eq("Hello there.")
    stored = ActiveRecord::Base.connection.select_value("SELECT body FROM action_text_rich_texts WHERE record_type = 'StoredFile'")
    expect(stored).to be_present
    expect(stored).not_to include("Hello")
  end

  it "is the owner's alone to write, and only a recording has one" do
    interview = recording
    picture = recording(kind: "image")

    expect { interview.write_transcript!("<p>Mine</p>", by: create(:user)) }.to raise_error(StoredFile::NotOwner)
    expect { picture.write_transcript!("<p>Mine</p>", by: picture.uploader) }.to raise_error(StoredFile::Transcript::NotTranscribable)
    expect([ interview, picture ].map { it.reload.transcript? }).to eq([ false, false ])
  end

  it "refuses a picture, a player or a file in the text, and keeps the one it had" do
    interview = recording
    interview.write_transcript!("<p>Kept</p>", by: interview.uploader)
    media = [ %(<action-text-attachment sgid="#{interview.attachable_sgid}"></action-text-attachment>), '<img src="https://elsewhere.test/pixel.png">', '<video src="/files/x"></video>' ]

    media.each do |node|
      expect { interview.write_transcript!("<p>New</p>#{node}", by: interview.uploader) }.to raise_error(ActiveRecord::RecordInvalid)
    end

    expect(interview.errors[:transcript]).to eq([ I18n.t("activerecord.errors.models.stored_file.attributes.transcript.holds_media") ])
    expect(StoredFile.find(interview.id).transcript.to_plain_text).to eq("Kept")
  end

  it "refuses a file that malformed text names only on a later read" do
    interview = recording
    hidden = %(<form><mglyph><tr><form><mtext></form></style></math><form><math><mtext></math></form><math><mtext></form><form><math></math></form><form><mglyph><td><caption><style></mglyph></math><action-text-attachment sgid="#{recording.attachable_sgid}"></action-text-attachment>)

    expect { interview.write_transcript!(hidden, by: interview.uploader) }.to raise_error(ActiveRecord::RecordInvalid)

    expect(interview.errors.details[:transcript]).to eq([ { error: :holds_media } ])
  end

  it "refuses text that still changes after every read allowed" do
    interview = recording
    stub_const("SettledRichText::READS", 1)

    expect { interview.write_transcript!("<form><mglyph><tr><form><mtext></form></style></math><form><math><mtext></math></form><math><mtext></form><form><math></math></form><form><mglyph><td><caption><style></mglyph></math>", by: interview.uploader) }.to raise_error(ActiveRecord::RecordInvalid)

    expect(interview.errors.details[:transcript]).to eq([ { error: :unreadable } ])
  end

  it "refuses text longer than the limit" do
    interview = recording
    stub_const("StoredFile::Transcript::LENGTH", 20)

    expect { interview.write_transcript!("<p>#{"word " * 10}</p>", by: interview.uploader) }.to raise_error(ActiveRecord::RecordInvalid)

    expect(interview.errors.details[:transcript]).to eq([ { error: :too_long } ])
  end

  it "has none once its owner empties the editor, or while it holds only space" do
    interview = recording
    interview.write_transcript!("<p>Words</p>", by: interview.uploader)
    expect(interview.transcript?).to be(true)

    interview.write_transcript!("<p><br></p><p>&nbsp;</p>", by: interview.uploader)

    expect(StoredFile.find(interview.id).transcript?).to be(false)
  end

  it "goes with its recording" do
    interview = recording
    interview.write_transcript!("<p>Words</p>", by: interview.uploader)

    expect { interview.release! }.to change { ActionText::RichText.where(record_type: "StoredFile").count }.from(1).to(0)
  end

  it "fills no more paragraphs than the cap" do
    video = recording(kind: "video")
    vtt = "WEBVTT\n\n00:01.000 --> 00:02.000\n<v Ada>One\n\n00:02.000 --> 00:03.000\n<v Grace>Two\n\n00:03.000 --> 00:04.000\n<v Ada>Three\n"
    perform_enqueued_jobs { video.replace_caption!(upload: StringIO.new(vtt), language: "en", by: video.uploader) }
    stub_const("StoredFile::Transcript::PARAGRAPHS", 2)

    video.fill_transcript!(video.captions.sole, by: video.uploader)

    expect(video.transcript.to_plain_text).to include("One", "Two")
    expect(video.transcript.to_plain_text).not_to include("Three")
  end

  it "fills from a video's captions: a paragraph for each speaker and after each pause, with the words alone" do
    video = recording(kind: "video")
    vtt = <<~VTT
      WEBVTT

      00:00:01.000 --> 00:00:02.000 line:0
      <v Ana & Bo>Hello <i>there</i>,</v>

      00:00:02.100 --> 00:00:03.000
      <v Ana & Bo>how are you?</v>

      00:00:03.100 --> 00:00:04.000
      <v Cy>1 &lt; 2</v>

      00:00:09.000 --> 00:00:10.000
      [Music]

      00:00:10.100 --> 00:00:11.000
      [Music]
    VTT
    caption = perform_enqueued_jobs { video.replace_caption!(upload: StringIO.new(vtt), language: "en", by: video.uploader) }

    video.fill_transcript!(caption.reload, by: video.uploader)

    expect(video.reload.transcript.body.to_html).to eq("<p><strong>Ana &amp; Bo:</strong> Hello there, how are you?</p><p><strong>Cy:</strong> 1 &lt; 2</p><p>[Music] [Music]</p>")
  end

  it "fills only from a ready caption of the same video, and only for its owner" do
    video = recording(kind: "video")
    other = recording(kind: "video", uploader: video.uploader)
    elsewhere = perform_enqueued_jobs { other.replace_caption!(upload: StringIO.new("WEBVTT\n\n00:01.000 --> 00:02.000\nHi\n"), language: "en", by: video.uploader) }.reload
    preparing = video.replace_caption!(upload: StringIO.new("WEBVTT\n\n00:01.000 --> 00:02.000\nHi\n"), language: "en", by: video.uploader)

    [ elsewhere, preparing ].each do |caption|
      expect { video.fill_transcript!(caption, by: video.uploader) }.to raise_error(StoredFile::Transcript::NotTranscribable)
    end
    expect { other.fill_transcript!(elsewhere, by: create(:user)) }.to raise_error(StoredFile::NotOwner)
    expect([ video, other ].map { it.reload.transcript? }).to eq([ false, false ])
  end
end
