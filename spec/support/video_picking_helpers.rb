# Picks a two-second video through the memory form's add button.
module VideoPickingHelpers
  def clip(name)
    require_media_tools("ffmpeg", "ffprobe", "exiftool")
    path = File.join(Dir.mktmpdir, name)
    system("ffmpeg", "-v", "error", "-y", "-f", "lavfi", "-i", "testsrc=size=160x90:rate=10:duration=2", "-c:v", "libvpx", path, exception: true)
    path
  end

  def add_video(path)
    click_button form_text("add.button")
    find("[role='menuitem']", text: form_text("add.video")).click
    find("[data-memory-add-target='picker']", visible: :all).set(path)
  end
end

RSpec.configure { |config| config.include VideoPickingHelpers, type: :system }
