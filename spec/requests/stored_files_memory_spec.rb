require "rails_helper"
require "objspace"

# A large recording goes in, is cleaned, sealed and served back without any step holding it whole in this process.
RSpec.describe "Stored files and large files", type: :request,
  skip: (%w[ffmpeg ffprobe exiftool].all? { |tool| ENV.fetch("PATH").split(File::PATH_SEPARATOR).any? { File.executable?(File.join(it, tool)) } } ? false : "ffmpeg, ffprobe and exiftool must be on the PATH") do
  include StoredFileFixtures

  def file_megabytes = 120

  # The shipped audio ceiling is 100 MB, so this run raises it, and the length, for as long as the example takes.
  def with_audio_limits(size:, seconds:)
    audio = StoredFiles.config.audio
    was = audio.to_h.slice(:size, :seconds)
    audio.merge!(size:, seconds:)
    yield
  ensure
    audio.merge!(was)
  end

  def string_bytes
    GC.start
    ObjectSpace.memsize_of_all(String)
  end

  # The most String bytes alive at once while the block runs, less those before it, sampled by a second thread that
  # collects first. Resident size is no measure here: Active Storage reads in 5 MB Strings that the allocator keeps.
  def peak_string_growth_megabytes
    before = string_bytes
    peak = before
    running = true
    sampler = Thread.new do
      while running
        peak = [ peak, string_bytes ].max
        sleep(0.05)
      end
    end
    begin
      yield
    ensure
      running = false
      sampler.join
    end
    (peak - before) / 1024.0**2
  end

  def seconds = file_megabytes * 1024**2 / (48_000 * 4)

  around { |example| with_audio_limits(size: 200.megabytes, seconds: seconds + 60) { example.run } }

  it "processes and serves a recording of 120 MB with growth far below its size" do
    Dir.mktmpdir("large_recording") do |directory|
      source = File.join(directory, "large.wav")
      system("ffmpeg", "-v", "error", "-y", "-f", "lavfi", "-i", "anullsrc=r=48000:cl=stereo", "-t", seconds.to_s, "-c:a", "pcm_s16le", source, exception: true)
      stored_file = create(:stored_file, kind: "audio")
      File.open(source, "rb") { |io| stored_file.upload.attach(io:, filename: "upload", content_type: "audio/wav", identify: false) }
      revision = stored_file.begin_processing!
      sign_in(stored_file.uploader)

      processed = peak_string_growth_megabytes { stored_file.process(revision) }
      sent = Digest::SHA256.new
      downloaded = peak_string_growth_megabytes { headers_the_app_sends(stored_file_original_path(stored_file.signed_id(purpose: :stored_file))) { sent.update(it) } }

      aggregate_failures do
        expect(stored_file.reload.state).to eq("ready")
        expect(File.size(source)).to be > file_megabytes * 1024**2 * 0.99
        expect(sent.hexdigest).to eq(Digest::SHA256.file(source).hexdigest)
        expect(processed).to be < file_megabytes / 4.0
        expect(downloaded).to be < file_megabytes / 4.0
      end
    end
  end
end
