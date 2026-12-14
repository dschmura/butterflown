require "rails_helper"

# What a recording keeps after cleaning: its sound, decoded and encoded afresh into an M4A, and nothing the uploader wrote around it.
RSpec.describe StoredFile::AudioCleaning, skip: (%w[ffmpeg ffprobe exiftool].all? { |tool| ENV.fetch("PATH").split(File::PATH_SEPARATOR).any? { File.executable?(File.join(it, tool)) } } || ENV["GITHUB_ACTIONS"].present? ? false : "ffmpeg, ffprobe and exiftool must be on the PATH (on GitHub Actions their absence fails)") do
  before(:context) do
    @recordings = Dir.mktmpdir("recordings")
    system("sh", Rails.root.join("spec/fixtures/files/stored_files/audio/make.sh").to_s, @recordings, exception: true)
  end

  after(:context) { FileUtils.remove_entry(@recordings) }

  def recording_path(name) = File.join(@recordings, name)

  after { Array(@cleaned_here).each(&:discard) }

  def clean(name, **options)
    File.open(recording_path(name), "rb") { |io| described_class.clean(io, **{ seconds: 1800 }.merge(options)) }.tap { (@cleaned_here ||= []) << it }
  end

  def bytes_of(cleaned) = File.binread(cleaned.path)

  def refused_for
    yield
    nil
  rescue StoredFile::Cleaning::Refused => error
    error.reason
  end

  def probe_of(cleaned) = StoredFile::MediaTools.probe(cleaned.path)

  def tag_keys(report)
    [ report["format"]["tags"], *report["streams"].map { it["tags"] } ].compact.flat_map { it.keys.map(&:downcase) }
  end

  # The report of the cleaned M4A is the last probe of a clean; the earlier ones are of the upload and of the decoded WAV.
  def change_output_report
    calls = 0
    allow(StoredFile::MediaTools).to receive(:probe).and_wrap_original do |original, path|
      original.call(path).tap { |report| yield report if (calls += 1) == 3 }
    end
  end

  def planted = %w[title artist comment location]

  describe StoredFile::Cleaning::Cleaned do
    def made(**given) = described_class.new(content_type: "audio/mp4", extension: "m4a", width: nil, height: nil, **given)

    it "carries bytes or a path, and refuses both or neither" do
      aggregate_failures do
        expect { made }.to raise_error(ArgumentError)
        expect { made(bytes: "x", path: "/tmp/x") }.to raise_error(ArgumentError)
        expect(made(bytes: "abc").size).to eq(3)
      end
    end

    it "measures a path by its file, and discarding it removes the file" do
      Tempfile.create("carried", binmode: true) do |file|
        file.write("abcd")
        file.flush
        carried = made(path: file.path)

        sized = carried.size
        carried.discard

        expect(sized).to eq(4)
        expect(File.exist?(file.path)).to be(false)
      end
    end

    it "gives a path to a reader as an open file, never as a copy of it held in memory" do
      Tempfile.create("carried", binmode: true) do |file|
        file.write("abcd")
        file.flush

        made(path: file.path).reading { |io| expect(io).to be_a(File) }
      end
    end

    it "gives its content to a reader as an IO, from bytes or from a path" do
      Tempfile.create("carried", binmode: true) do |file|
        file.write("abcd")
        file.flush

        expect(made(path: file.path).reading(&:read)).to eq("abcd")
        expect(made(bytes: "abcd").reading(&:read)).to eq("abcd")
      end
    end
  end

  describe ".clean" do
    it "hands back the output as a file it never read whole, and leaves nothing in the directory it worked in" do
      allow(File).to receive(:binread).and_call_original
      allow(File).to receive(:read).and_call_original
      allow(IO).to receive(:binread).and_call_original
      made_in = []
      allow(Dir).to receive(:mktmpdir).and_wrap_original { |original, *args, &block| original.call(*args) { |directory| made_in << directory and block.call(directory) } }

      cleaned = clean("tagged.m4a")

      aggregate_failures do
        expect(cleaned).to have_attributes(bytes: nil, path: a_string_ending_with(".m4a"))
        expect(File.size(cleaned.path)).to be_positive
        expect(File).not_to have_received(:binread).with(cleaned.path)
        expect(File).not_to have_received(:read).with(cleaned.path)
        expect(IO).not_to have_received(:binread).with(cleaned.path)
        expect(made_in).to all(satisfy { !File.exist?(it) })
      end
    end

    it "leaves no output file behind when it refuses a clean" do
      kept = []
      allow(StoredFile::AudioCleaning).to receive(:verify!).and_wrap_original { |original, output, seconds| kept << output and original.call(output, seconds) }
      allow(StoredFile::Details).to receive(:leftovers).and_return({ "File:MIMEType" => "audio/mp4", "Composite:GPSLatitude" => 12.34 })

      reason = refused_for { clean("tagged.mp3") }

      expect(reason).to eq(:not_cleaned)
      expect(kept).not_to be_empty
      expect(kept).to all(satisfy { !File.exist?(it) })
    end

    it "turns an MP3 into an M4A of AAC and drops its tags, chapters and cover" do
      cleaned = clean("tagged.mp3")
      report = probe_of(cleaned)

      expect(cleaned).to have_attributes(content_type: "audio/mp4", extension: "m4a", width: nil, height: nil)
      expect(report["streams"].map { it.values_at("codec_type", "codec_name") }).to eq([ %w[audio aac] ])
      expect(tag_keys(report) & planted).to be_empty
      expect(bytes_of(cleaned)).not_to include("Planted")
    end

    it "keeps AAC an M4A and drops its tags, its chapters, its chapter track and its position" do
      cleaned = clean("tagged.m4a")
      report = probe_of(cleaned)

      expect(tag_keys(report) & planted).to be_empty
      expect(report["streams"].size).to eq(1)
      expect(bytes_of(cleaned)).not_to include("Planted")
    end

    it "leaves no position in the output that exiftool reads, where the upload had one" do
      cleaned = clean("tagged.m4a")
      Dir.mktmpdir do |directory|
        File.binwrite(File.join(directory, "out.m4a"), bytes_of(cleaned))

        expect(StoredFile::Details.read(recording_path("tagged.m4a"))).to include("gps_latitude")
        expect(StoredFile::Details.read(File.join(directory, "out.m4a"))).not_to include("gps_latitude")
      end
    end

    it "carries nothing a joined MP3's second part held: no tag, no cover, no JPEG" do
      cleaned = clean("joined.mp3")

      expect(bytes_of(cleaned)).not_to include("Joined_title", "Joined_artist")
      expect(bytes_of(cleaned)).not_to include("\xFF\xD8\xFF".b)
      expect(tag_keys(probe_of(cleaned)) & planted).to be_empty
    end

    it "brings 5.1 FLAC down to stereo AAC in an M4A" do
      cleaned = clean("surround.flac")

      expect(probe_of(cleaned)["streams"].map { it.values_at("codec_name", "channels") }).to eq([ [ "aac", 2 ] ])
    end

    it "cleans a WAV as audio whatever it was named" do
      FileUtils.cp(recording_path("plain.wav"), recording_path("notes.txt"))

      cleaned = clean("notes.txt")

      expect(cleaned).to have_attributes(content_type: "audio/mp4", extension: "m4a")
    end

    it "refuses bytes that are not audio, as not_allowed" do
      reason = File.open(file_fixture("stored_files/details.jpg"), "rb") { |io| refused_for { described_class.clean(io, seconds: 1800) } }

      expect(reason).to eq(:not_allowed)
    end

    it "refuses a recording whose header claims more than the seconds given, without decoding it" do
      allow(StoredFile::MediaTools).to receive(:ffmpeg).and_call_original

      reason = refused_for { clean("tagged.m4a", seconds: 1) }

      expect(reason).to eq(:too_long)
      expect(StoredFile::MediaTools).not_to have_received(:ffmpeg)
    end

    it "refuses a longer file by its own length" do
      reason = refused_for { clean("long.m4a", seconds: 10) }

      expect(reason).to eq(:too_long)
    end

    it "refuses a recording whose timestamps hide its length, by the length it decodes to" do
      header = StoredFile::AudioCleaning.duration(recording_path("fake_length.m4a"))

      reason = refused_for { clean("fake_length.m4a", seconds: 3) }

      expect(header).to be < 3
      expect(reason).to eq(:too_long)
    end

    it "refuses a file with no audio in it, as no_audio" do
      allow(StoredFile::MediaTools).to receive(:probe).and_return({ "format" => { "format_name" => "mp3" }, "streams" => [ { "codec_type" => "video" } ] })

      reason = refused_for { clean("plain.wav") }

      expect(reason).to eq(:no_audio)
    end

    it "decodes to a WAV and encodes from it, copying nothing" do
      allow(StoredFile::MediaTools).to receive(:ffmpeg).and_call_original

      clean("tagged.mp3")

      expect(StoredFile::MediaTools).to have_received(:ffmpeg).with(anything, end_with("decoded.wav"), include("-ar", "48000", "-c:a", "pcm_s16le", "-f", "wav", "-map_metadata", "-1")).ordered
      expect(StoredFile::MediaTools).to have_received(:ffmpeg).with(end_with("decoded.wav"), end_with(".m4a"), include("-c:a", "aac", "-ac", "2", "-f", "ipod", "-t", "1800")).ordered
      expect(StoredFile::MediaTools).not_to have_received(:ffmpeg).with(anything, anything, include("copy"))
    end

    it "refuses a clean whose output still carries a tag, as not_cleaned" do
      change_output_report { |report| report["format"]["tags"] = { "title" => "left behind" } }

      reason = refused_for { clean("tagged.mp3") }

      expect(reason).to eq(:not_cleaned)
    end

    it "refuses a clean whose output names an encoder other than ffmpeg's own, as not_cleaned" do
      change_output_report { |report| report["streams"].first["tags"] = { "encoder" => "Planted Phone 17.2" } }

      reason = refused_for { clean("tagged.mp3") }

      expect(reason).to eq(:not_cleaned)
    end

    it "keeps only the encoder values ffmpeg writes itself, naming libx264 or aac, refusing a name that merely starts like one" do
      values = [ "Lavender_12.34", "Lavf phone", "Lavc libx264 planted", "Planted Lavf62.3.100", "Lavc Planted_12_3456", "Lavc62.11.100 libx264", "Lavf62.3.100", "Lavc libx264", "Lavc aac" ]

      reasons = values.map do |value|
        change_output_report { |report| report["streams"].first["tags"] = { "encoder" => value } }
        refused_for { clean("tagged.mp3") }
      end

      expect(reasons).to eq([ :not_cleaned, :not_cleaned, :not_cleaned, :not_cleaned, :not_cleaned, nil, nil, nil, nil ])
    end

    it "refuses a clean whose output has a second stream, as not_cleaned" do
      change_output_report { |report| report["streams"] << { "codec_type" => "video" } }

      reason = refused_for { clean("tagged.mp3") }

      expect(reason).to eq(:not_cleaned)
    end

    it "refuses a clean whose output runs longer than the seconds given, as not_cleaned" do
      change_output_report { |report| report["format"]["duration"] = "9999" }

      reason = refused_for { clean("tagged.mp3") }

      expect(reason).to eq(:not_cleaned)
    end

    it "refuses a clean whose output exiftool still finds a position in, as not_cleaned" do
      allow(StoredFile::Details).to receive(:leftovers).and_return({ "File:MIMEType" => "audio/mp4", "Composite:GPSLatitude" => 12.34 })

      reason = refused_for { clean("tagged.mp3") }

      expect(reason).to eq(:not_cleaned)
    end

    it "refuses a clean whose output exiftool finds any place, maker or author tag in, and keeps ffmpeg's own encoder" do
      found = [ { "Keys:Make" => "Planted" }, { "Keys:LocationName" => "Planted" }, { "UserData:Comment" => "Planted" }, { "ItemList:Encoder" => "Planted 1.0" },
                { "ItemList:Encoder" => "Lavf62.3.100" }, {} ]

      reasons = found.map do |tags|
        allow(StoredFile::Details).to receive(:leftovers).and_return({ "File:MIMEType" => "audio/mp4", **tags })
        refused_for { clean("tagged.mp3") }
      end

      expect(reasons).to eq([ :not_cleaned, :not_cleaned, :not_cleaned, :not_cleaned, nil, nil ])
    end

    it "refuses as media_tool_missing a clean with no exiftool to check it" do
      stub_const("StoredFile::Details::EXIFTOOL", "/nonexistent/exiftool")

      reason = refused_for { clean("tagged.mp3") }

      expect(reason).to eq(:media_tool_missing)
    end

    it "refuses as not_cleaned a clean exiftool failed to read" do
      Dir.mktmpdir("exiftool") do |directory|
        stub_const("StoredFile::Details::EXIFTOOL", File.join(directory, "exiftool").tap { File.write(it, "#!/bin/sh\nexit 1\n", perm: 0o755) })

        reason = refused_for { clean("tagged.mp3") }

        expect(reason).to eq(:not_cleaned)
      end
    end

    it "takes the default audio stream, not the first" do
      cleaned = clean("two_tracks.m4a")

      expect(probe_of(cleaned)["format"]["duration"].to_f).to be_within(0.3).of(1.0)
    end

    it "takes the track it is given over the default one" do
      cleaned = clean("two_tracks.m4a", track: 0)

      expect(probe_of(cleaned)["format"]["duration"].to_f).to be_within(0.3).of(3.0)
    end

    it "refuses a track the file does not have, as not_allowed" do
      reason = refused_for { clean("tagged.mp3", track: 3) }

      expect(reason).to eq(:not_allowed)
    end

    it "refuses a track that is not a whole number from zero, as not_allowed" do
      allow(StoredFile::MediaTools).to receive(:ffmpeg).and_call_original

      reasons = [ -1, "0", 1.5, :first ].map { |track| refused_for { clean("tagged.mp3", track:) } }

      expect(reasons).to all(eq(:not_allowed))
      expect(StoredFile::MediaTools).not_to have_received(:ffmpeg)
    end

    it "refuses as not_cleaned, and reports it, an error nothing names" do
      allow(StoredFile::MediaTools).to receive(:probe).and_return({ "format" => "unexpected", "streams" => [ { "codec_type" => "audio" } ] })
      allow(Rails.error).to receive(:report)

      reason = refused_for { clean("tagged.mp3") }

      expect(reason).to eq(:not_cleaned)
      expect(Rails.error).to have_received(:report).with(an_instance_of(TypeError), handled: true)
    end

    it "reports the error that stopped it making the output file, not one from tidying up after it" do
      allow(Tempfile).to receive(:create).and_call_original
      allow(Tempfile).to receive(:create).with([ "cleaned", ".m4a" ]).and_raise(Errno::ENOSPC)
      allow(Rails.error).to receive(:report)

      reason = refused_for { clean("tagged.mp3") }

      expect(reason).to eq(:not_cleaned)
      expect(Rails.error).to have_received(:report).with(an_instance_of(Errno::ENOSPC), handled: true)
    end

    it "lets a restarting cell through, so the job retries" do
      allow(StoredFile::MediaTools).to receive(:probe).and_raise(HotCell::TransientFailure)

      expect { clean("tagged.mp3") }.to raise_error(HotCell::TransientFailure)
    end
  end

  describe ".duration" do
    it "reads the length a recording claims, in seconds" do
      length = described_class.duration(recording_path("plain.wav"))

      expect(length).to be_within(0.1).of(3.0)
    end
  end
end
