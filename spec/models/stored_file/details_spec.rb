require "rails_helper"

RSpec.describe StoredFile::Details do
  def extract(name = "details.jpg", filename: name)
    File.open(Rails.root.join("spec/fixtures/files/stored_files", name), "rb") { |io| described_class.extract(io, filename: filename) }
  end

  def with_exiftool(script)
    Dir.mktmpdir do |directory|
      path = File.join(directory, "exiftool")
      File.write(path, "#!/bin/sh\n#{script}\n")
      File.chmod(0o755, path)
      stub_const("StoredFile::Details::EXIFTOOL", path)
      yield directory
    end
  end

  describe ".extract" do
    it "reads the date with its offset, the GPS position and the title from a photo" do
      details = extract

      expect(details).to include("taken_at" => "2024-06-15T14:30:00+02:00", "gps_latitude" => 12.5,
                                 "gps_longitude" => 34.5, "title" => "Harbour at dusk")
    end

    it "reads the descriptive fields a photo carries" do
      details = extract

      expect(details).to include("orientation" => 6, "description" => "Boats in a harbour", "author" => "Test Author",
                                 "copyright" => "Test Copyright", "keywords" => %w[harbour boats], "width" => 1600, "height" => 1200)
    end

    it "keeps only fields it names" do
      details = extract

      expect(details.keys - described_class::FIELDS).to eq([])
    end

    it "never keeps the camera, the lens, the owner or any serial number" do
      details = extract

      expect(details.values.flatten.map(&:to_s)).not_to include("TestCam", "TestModel", "SN-0001", "LSN-0001", "Test Owner")
    end

    it "keeps the original file name as a detail" do
      expect(extract(filename: "holiday.jpg")["filename"]).to eq("holiday.jpg")
    end

    it "keeps the file name and size, and no descriptive field, from a file without metadata" do
      bytes = Vips::Image.black(4, 4).write_to_buffer(".png")

      details = described_class.extract(StringIO.new(bytes), filename: "blank.png")

      expect(details).to include("filename" => "blank.png", "width" => 4, "height" => 4)
      expect(details.keys & %w[taken_at title description author keywords gps_latitude]).to eq([])
    end

    it "records nothing, without raising, when exiftool is missing" do
      allow(Open3).to receive(:popen3).and_raise(Errno::ENOENT)

      expect(extract).to eq({})
    end

    it "records nothing, without raising, for bytes exiftool cannot read" do
      details = described_class.extract(StringIO.new("not an image"), filename: "x.jpg")

      expect(details).to eq({})
    end

    it "asks the cell, and never runs exiftool here, when the cell is on" do
      allow(StoredFiles::HotCell::Details::Exiftool).to receive_messages(enabled?: true, perform_in_hotcell: { "File:MIMEType": "image/jpeg", "File:ImageWidth": 10, "IFD0:Artist": "Cell Author" })
      allow(Open3).to receive(:popen3)

      details = extract

      expect(details).to eq("author" => "Cell Author", "width" => 10, "filename" => "details.jpg")
      expect(Open3).not_to have_received(:popen3)
    end

    it "sends the cell the file and nothing else, since the cell owns which tags it reads" do
      allow(StoredFiles::HotCell::Details::Exiftool).to receive_messages(enabled?: true, perform_in_hotcell: {})

      extract

      expect(StoredFiles::HotCell::Details::Exiftool).to have_received(:perform_in_hotcell).with([ an_instance_of(File) ], [])
    end

    it "keeps southern and western coordinates negative" do
      details = extract("gps_south_west.jpg")

      expect(details).to include("gps_latitude" => -12.5, "gps_longitude" => -34.5)
    end

    it "drops the placeholder description a camera writes, however it is cased or padded" do
      allow(StoredFiles::HotCell::Details::Exiftool).to receive_messages(enabled?: true, perform_in_hotcell: { "File:MIMEType": "image/jpeg", "IFD0:ImageDescription": "  olympus Digital Camera   " })

      expect(extract).not_to have_key("description")
    end

    [ "0000:00:00 00:00:00", "2026:02:30 10:00:00" ].each do |stamp|
      it "drops a date taken of #{stamp}, which no calendar holds" do
        allow(StoredFiles::HotCell::Details::Exiftool).to receive_messages(enabled?: true, perform_in_hotcell: { "File:MIMEType": "image/jpeg", "ExifIFD:DateTimeOriginal": stamp })

        expect(extract).not_to have_key("taken_at")
      end
    end

    it "keeps a description that only mentions a camera" do
      allow(StoredFiles::HotCell::Details::Exiftool).to receive_messages(enabled?: true, perform_in_hotcell: { "File:MIMEType": "image/jpeg", "IFD0:ImageDescription": "Digital camera club, spring" })

      expect(extract["description"]).to eq("Digital camera club, spring")
    end

    it "gives up on a slow exiftool at the deadline, kills it and records nothing" do
      stub_const("StoredFile::Details::DEADLINE", 2)
      with_exiftool("echo $$ > \"$(dirname \"$0\")/pid\"\nexec sleep 30") do |directory|
        details = extract

        pid = File.read(File.join(directory, "pid")).to_i
        expect(details).to eq({})
        expect { Process.kill(0, pid) }.to raise_error(Errno::ESRCH)
      end
    end

    it "keeps exiftool's warnings out of this process's output" do
      with_exiftool(%(echo "Warning: noisy" >&2\necho '[{"File:MIMEType": "image/png", "File:ImageWidth": 3}]')) do
        expect { expect(extract["width"]).to eq(3) }.not_to output.to_stderr_from_any_process
      end
    end

    it "shares the cell's deadline" do
      operation = Rails.root.join("hotcell/operations/stored_files.rb").read

      expect(operation).to include("deadline: #{described_class::DEADLINE}")
    end

    it "records nothing, without raising, when the cell fails" do
      allow(StoredFiles::HotCell::Details::Exiftool).to receive(:enabled?).and_return(true)
      allow(StoredFiles::HotCell::Details::Exiftool).to receive(:perform_in_hotcell).and_raise(HotCell::TransientFailure)

      expect(extract).to eq({})
    end
  end

  describe ".read" do
    def id3_frame(id, text) = id.b + [ text.bytesize + 1 ].pack("N") + "\x00\x00\x00".b + text.b

    def mp3_tagged_with(directory, artist:, title:)
      frames = id3_frame("TPE1", artist) + id3_frame("TIT2", title)
      File.join(directory, "tone.mp3").tap { File.binwrite(it, "ID3\x03\x00\x00".b + synchsafe(frames.bytesize) + frames + "\xFF\xFB\x90\x00".b + ("\x00".b * 413)) }
    end

    def synchsafe(number) = [ (number >> 21) & 0x7F, (number >> 14) & 0x7F, (number >> 7) & 0x7F, number & 0x7F ].pack("C4")

    it "reads a photo's fields from its path, with no file name" do
      details = described_class.read(Rails.root.join("spec/fixtures/files/stored_files/details.jpg").to_s)

      expect(details).to include("gps_latitude" => 12.5, "title" => "Harbour at dusk")
      expect(details).not_to have_key("filename")
    end

    it "reads nothing from a file with no tag it keeps" do
      Dir.mktmpdir do |directory|
        path = File.join(directory, "notes.txt").tap { File.write(it, "plain words") }

        expect(described_class.read(path)).to eq({})
      end
    end

    it "reads the artist and title of a recording, a type extract does not take" do
      Dir.mktmpdir do |directory|
        path = mp3_tagged_with(directory, artist: "Planted_artist", title: "Planted_title")

        expect(described_class.read(path)).to include("author" => "Planted_artist", "title" => "Planted_title")
      end
    end

    it "lets a cell that is restarting through, so the job retries" do
      allow(StoredFiles::HotCell::Details::Exiftool).to receive(:enabled?).and_return(true)
      allow(StoredFiles::HotCell::Details::Exiftool).to receive(:perform_in_hotcell).and_raise(HotCell::TransientFailure)

      expect { described_class.read(Rails.root.join("spec/fixtures/files/stored_files/details.jpg").to_s) }.to raise_error(HotCell::TransientFailure)
    end

    it "records nothing, without raising, for any other failure" do
      allow(StoredFiles::HotCell::Details::Exiftool).to receive(:enabled?).and_return(true)
      allow(StoredFiles::HotCell::Details::Exiftool).to receive(:perform_in_hotcell).and_raise(HotCell::PermanentFailure)

      expect(described_class.read(Rails.root.join("spec/fixtures/files/stored_files/details.jpg").to_s)).to eq({})
    end
  end

  describe ".leftovers" do
    def photo_path = Rails.root.join("spec/fixtures/files/stored_files/details.jpg").to_s

    def refusal_reason(path = photo_path)
      described_class.leftovers(path)
      nil
    rescue StoredFile::Cleaning::Refused => error
      error.reason
    end

    it "reads every place, maker and author tag, grouped by where exiftool found it, and the file's type" do
      tags = described_class.leftovers(photo_path)

      expect(tags).to include("File:MIMEType" => "image/jpeg", "Composite:GPSLatitude" => 12.5, "XMP-dc:Title" => "Harbour at dusk")
      expect(tags.keys.map { it.split(":").last }).not_to include("DateTimeOriginal", "Keywords", "Orientation")
    end

    it "asks exiftool for the tags the media cell's own read asks for" do
      require "hot_cell/server"
      require Rails.root.join("hotcell/media/operations/stored_files_media.rb").to_s

      expect(described_class::LEFTOVER_TAGS).to eq(StoredFilesMediaLeftovers::TAGS)
    end

    it "asks for every copy of a tag and every unknown one, as the cell does, so a second copy cannot hide behind the first" do
      allow(Open3).to receive(:popen3).and_call_original

      described_class.leftovers(photo_path)

      expect(Open3).to have_received(:popen3).with("exiftool", "-j", "-n", "-a", "-u", "-G1", *described_class::LEFTOVER_TAGS.map { "-#{it}" }, photo_path)
    end

    it "refuses as not_cleaned a read in which exiftool stopped at an error, or named a tag twice" do
      scripts = [ %(echo '[{"File:MIMEType": "video/mp4", "ExifTool:Error": "Truncated"}]'),
                  %(echo '[{"File:MIMEType": "video/mp4", "Keys:Encoder": "Lavf", "Keys:Encoder": "Planted"}]') ]

      reasons = scripts.map { |script| with_exiftool(script) { refusal_reason } }

      expect(reasons).to all(eq(:not_cleaned))
    end

    it "refuses as not_cleaned a read exiftool warns it stopped short, and passes one whose warning is minor" do
      scripts = [ %(echo '[{"File:MIMEType": "video/mp4", "ExifTool:Warning": "Invalid atom size"}]'),
                  %(echo '[{"File:MIMEType": "video/mp4", "ExifTool:Warning": "Truncated minor box [minor]"}]'),
                  %(echo '[{"File:MIMEType": "video/mp4", "ExifTool:Warning": "[minor] Skipping a few bytes"}]') ]

      reasons = scripts.map { |script| with_exiftool(script) { refusal_reason } }

      expect(reasons).to eq([ :not_cleaned, :not_cleaned, nil ])
    end

    it "refuses as not_cleaned an MP4 whose bogus atom stops exiftool before the software tag it holds" do
      skip "ffmpeg and exiftool must be on the PATH (on GitHub Actions their absence fails)" unless %w[ffmpeg exiftool].all? { system(it, "-version", out: File::NULL, err: File::NULL) || system(it, "-ver", out: File::NULL, err: File::NULL) } || ENV["GITHUB_ACTIONS"].present?

      reasons = Dir.mktmpdir("atoms") do |directory|
        planted = File.join(directory, "planted.mp4")
        system("ffmpeg", "-v", "error", "-f", "lavfi", "-i", "testsrc2=s=64x36:r=10:d=1", "-c:v", "libx264", "-pix_fmt", "yuv420p", "-movflags", "+faststart", planted, exception: true)
        system("exiftool", "-q", "-overwrite_original", "-Keys:Software=Planted_software", planted, exception: true)
        bytes = File.binread(planted)
        moov = bytes.index("moov") - 4
        File.binwrite(File.join(directory, "bogus.mp4"), bytes.byteslice(0, moov) + "\x00\x00\x00\x02xx".b + bytes.byteslice(moov..))
        [ described_class.leftovers(planted).keys, refusal_reason(File.join(directory, "bogus.mp4")) ]
      end

      expect(reasons).to match([ include("Keys:Software"), :not_cleaned ])
    end

    it "refuses as media_tool_missing when there is no exiftool to read with" do
      stub_const("StoredFile::Details::EXIFTOOL", "/nonexistent/exiftool")

      expect(refusal_reason).to eq(:media_tool_missing)
    end

    it "refuses as not_cleaned a read that failed, answered nonsense or never named the file's type" do
      scripts = [ "exit 1", "echo nonsense", "echo '[]'", %(echo '[{"SourceFile": "x"}]') ]

      reasons = scripts.map { |script| with_exiftool(script) { refusal_reason } }

      expect(reasons).to all(eq(:not_cleaned))
    end

    it "refuses as not_cleaned a read stopped at the deadline" do
      stub_const("StoredFile::Details::DEADLINE", 1)

      reason = with_exiftool("exec sleep 30") { refusal_reason }

      expect(reason).to eq(:not_cleaned)
    end

    it "reads in the media cell when it is on" do
      allow(StoredFiles::HotCell::Media::Leftovers).to receive(:enabled?).and_return(true)
      allow(StoredFiles::HotCell::Media::Leftovers).to receive(:perform_in_hotcell).and_return({ "File:MIMEType": "video/mp4", "Keys:Make": "Planted" })

      tags = described_class.leftovers(photo_path)

      expect(tags).to eq("File:MIMEType" => "video/mp4", "Keys:Make" => "Planted")
    end

    it "refuses as not_cleaned a cell that could not read the file" do
      allow(StoredFiles::HotCell::Media::Leftovers).to receive(:enabled?).and_return(true)
      allow(StoredFiles::HotCell::Media::Leftovers).to receive(:perform_in_hotcell).and_raise(HotCell::PermanentFailure)

      expect(refusal_reason).to eq(:not_cleaned)
    end

    it "lets a restarting cell through, so the job retries" do
      allow(StoredFiles::HotCell::Media::Leftovers).to receive(:enabled?).and_return(true)
      allow(StoredFiles::HotCell::Media::Leftovers).to receive(:perform_in_hotcell).and_raise(HotCell::TransientFailure)

      expect { described_class.leftovers(photo_path) }.to raise_error(HotCell::TransientFailure)
    end
  end

  describe ".from_probe" do
    def probed(format: {}, chapters: nil) = { "format" => { "tags" => format }, "streams" => [], "chapters" => chapters }.compact

    it "reads a video's position from its ISO 6709 location, in decimal degrees, as a phone writes it in either place" do
      places = [ { "location" => "+12.3456-045.6789/" }, { "com.apple.quicktime.location.ISO6709" => "-12.3456+145.6789+010.000/" } ]

      read = places.map { described_class.from_probe(probed(format: it)).values_at("gps_latitude", "gps_longitude") }

      expect(read).to eq([ [ 12.3456, -45.6789 ], [ -12.3456, 145.6789 ] ])
    end

    it "keeps no position past the poles or the date line, in degrees and minutes, or in no form at all" do
      locations = [ "+95.0000-045.0000/", "+12.0000-185.0000/", "+1234.56-04545.67/", "+0030.00-00030.00/", "Planted place", "+12.3456" ]

      read = locations.map { described_class.from_probe(probed(format: { "location" => it })).slice("gps_latitude", "gps_longitude") }

      expect(read).to all(eq({}))
    end

    it "reads a video's chapters as their start and title, in order, through the text rules" do
      chapters = [ { "start_time" => "0.000000", "tags" => { "title" => "Opening" } }, { "start_time" => "75.5", "tags" => { "TITLE" => "Mid\u0007dle" } },
                   { "start_time" => "3725", "tags" => {} } ]

      read = described_class.from_probe(probed(chapters:))

      expect(read["chapters"]).to eq([ { "start" => 0.0, "title" => "Opening" }, { "start" => 75.5, "title" => "Mid dle" }, { "start" => 3725.0 } ])
      expect(described_class::FIELDS).to include("chapters")
    end

    it "labels a kept chapter by its start on the clock and its title, and reads nothing else as one" do
      chapters = [ { "start" => 75.5, "title" => "Middle" }, { "start" => 3725.0 }, { "start" => "soon", "title" => "Planted" }, "0:00 Opening", nil ]

      labels = chapters.map { described_class.chapter_label(it) }

      expect(labels).to eq([ "1:15 Middle", "1:02:05", nil, nil, nil ])
    end

    it "keeps no chapter whose start is not a number of seconds, and at most the chapter limit" do
      chapters = [ { "start_time" => "soon" }, { "start_time" => -1 }, { "tags" => { "title" => "No start" } } ] +
                 Array.new(described_class::CHAPTER_LIMIT + 5) { |index| { "start_time" => index.to_s } }

      read = described_class.from_probe(probed(chapters:))

      expect(read["chapters"].size).to eq(described_class::CHAPTER_LIMIT)
      expect(read["chapters"].first).to eq("start" => 0.0)
    end

    it "reads a recording's day from a phone's creation date, else its creation time, where it names no date" do
      times = [ { "com.apple.quicktime.creationdate" => "2024-06-15T23:30:00-0700", "creation_time" => "2024-06-16T06:30:00.000000Z" },
                { "creation_time" => "2024-06-16T06:30:00.000000Z" }, { "date" => "2023-01-02", "creation_time" => "2024-06-16T06:30:00.000000Z" } ]

      read = times.map { described_class.from_probe(probed(format: it))["taken_at"] }

      expect(read).to eq(%w[2024-06-15 2024-06-16 2023-01-02])
    end
  end

  describe ".streams" do
    it "lists each audio and video stream by its kind, its ordinal among that kind's, a language code and a sound's channels" do
      report = { "streams" => [
        { "codec_type" => "video", "tags" => { "language" => "eng", "title" => "Planted_title" } },
        { "codec_type" => "audio", "channels" => 2, "tags" => { "LANGUAGE" => "fre", "title" => "Planted_title", "handler_name" => "Planted" } },
        { "codec_type" => "video", "disposition" => { "attached_pic" => 1 } },
        { "codec_type" => "subtitle", "tags" => { "language" => "eng" } },
        { "codec_type" => "audio", "channels" => 6 },
        { "codec_type" => "video", "channels" => 2 }
      ] }

      streams = described_class.streams(report)

      expect(streams).to eq([ { "kind" => "video", "track" => 0, "language" => "eng" }, { "kind" => "audio", "track" => 0, "language" => "fre", "channels" => 2 },
                              { "kind" => "audio", "track" => 1, "channels" => 6 }, { "kind" => "video", "track" => 1 } ])
    end

    it "keeps no language that is not two or three lowercase letters, nor the code for none" do
      languages = [ "English", "en-US", "ENG", "e", "engl", "und", "fr\n", 7, nil ]

      streams = described_class.streams("streams" => languages.map { { "codec_type" => "audio", "tags" => { "language" => it } } })

      expect(streams.map { it.key?("language") }).to all(be(false))
    end

    it "keeps no channel count that is not a positive whole number, and reads a report of any other shape as no streams" do
      streams = described_class.streams("streams" => [ { "codec_type" => "audio", "channels" => "2" }, { "codec_type" => "audio", "channels" => 0 }, "audio" ])

      expect(streams).to eq([ { "kind" => "audio", "track" => 0 }, { "kind" => "audio", "track" => 1 } ])
      expect([ described_class.streams({}), described_class.streams("streams" => "audio") ]).to eq([ [], [] ])
    end
  end

  describe ".text" do
    it "turns a control character, an override and an isolate into spaces" do
      expect(described_class.text("Sales\u0007rose\u202Eslowly\u2066all\u202Ayear")).to eq("Sales rose slowly all year")
    end

    it "keeps the marks right-to-left titles use, as they were written" do
      titles = [ "\u05E9\u05DC\u05D5\u05DD\u200F 2026", "\u0633\u0644\u0627\u0645\u061C 2026", "Sales\u200E 2026" ]

      expect(titles.map { described_class.text(it) }).to eq(titles)
    end

    it "keeps no more than the text limit" do
      expect(described_class.text("a" * (described_class::TEXT_LIMIT + 1)).length).to eq(described_class::TEXT_LIMIT)
    end
  end

  describe ".date" do
    it "reads the day of a kept date taken" do
      expect(described_class.date("2026-05-04T10:20:30+02:00")).to eq(Date.new(2026, 5, 4))
    end

    it "answers nil, without raising, for a stored date no calendar holds or that is not a date" do
      values = [ "0000-00-00T00:00:00", "2026-02-30T10:00:00", "soon", "", nil, 2026 ]

      expect(values.map { described_class.date(it) }).to all(be_nil)
    end
  end
end
