require "rails_helper"

# Active Storage through a real Hot Cell spawned as its own process (a cell forked from a process that has run
# libvips crashes on Linux): every allowed image type thumbnails and analyzes there, and failures are classified.
RSpec.describe "Active Storage through a Hot Cell" do
  include HotCellProcess

  fixtures = {
    "image/png" => "sample.png", "image/jpeg" => "sample.jpg", "image/gif" => "sample.gif",
    "image/webp" => "sample.webp", "image/heic" => "sample.heic", "image/heif" => "sample.heif", "image/avif" => "sample.avif"
  }

  def upload(name, content_type)
    ActiveStorage::Blob.create_and_upload!(io: Rails.root.join("spec/fixtures/files/hotcell", name).open,
                                           filename: name, content_type: content_type)
  end

  def thumbnail(blob) = blob.variant(resize_to_limit: [ 8, 8 ]).processed

  def cell_operations
    performed = []
    subscriber = ActiveSupport::Notifications.subscribe("perform.hot_cell") { |*, payload| performed << payload[:operation] }
    yield
    performed
  ensure
    ActiveSupport::Notifications.unsubscribe(subscriber)
  end

  before(:all) do
    Vips::Image.new_from_file(Rails.root.join("spec/fixtures/files/hotcell/sample.png").to_s).thumbnail_image(8).write_to_buffer(".png")
    @root = Dir.mktmpdir("hotcell", "/tmp")
    @pid = spawn_cell(@root)
    @saved = [ HotCell.root, ActiveStorage.variant_transformer, ActiveStorage.analyzers ]
    HotCell.root = @root
    ActiveStorage.variant_transformer = ActiveStorage::HotCell::Client::Transformers::Image::Vips
    ActiveStorage.analyzers = [ ActiveStorage::HotCell::Client::Analyzers::Image::Vips ]
  end

  after(:all) do
    HotCell.root, ActiveStorage.variant_transformer, ActiveStorage.analyzers = @saved if @saved
    stop_cell(@pid)
    FileUtils.rm_rf(@root) if @root
  end

  it "covers every allowed image type" do
    expect(fixtures.keys).to match_array(ApplicationRecord::IMAGE_CONTENT_TYPES)
  end

  fixtures.each do |content_type, name|
    it "thumbnails #{content_type} through the cell" do
      blob = upload(name, content_type)
      variant = nil

      operations = cell_operations { variant = thumbnail(blob) }

      expect(operations).to include("active_storage.transformers.image.vips")
      expect(variant.image.download.bytesize).to be > 0
    end
  end

  it "records width and height through the cell" do
    blob = upload("sample.png", "image/png")

    operations = cell_operations { blob.analyze }

    expect(operations).to include("active_storage.analyzers.image.vips")
    expect(blob.metadata.slice("width", "height")).to eq("width" => 16, "height" => 16)
  end

  it "turns and cuts a photo through the cell" do
    image = upload("sample.png", "image/png").then { |blob| Struct.new(:blob) { delegate_missing_to :blob }.new(blob) }
    framed = nil

    operations = cell_operations { framed = Photo::Framing.parse("90 0 0 5000 10000").copy_of(image, resize_to_limit: [ 1200, 1200 ]) }

    expect(operations).to include("active_storage.transformers.image.vips")
    expect(Vips::Image.new_from_buffer(framed, "").size).to eq([ 8, 16 ])
  end

  it "classifies broken bytes as a permanent failure" do
    expect { thumbnail(upload("truncated.png", "image/png")) }.to raise_error(HotCell::PermanentFailure)
  end

  it "classifies an unreachable cell as a transient failure" do
    cell_root = HotCell.root
    Dir.mktmpdir("hotcell", "/tmp") do |nobody_listening|
      HotCell.root = nobody_listening

      expect { thumbnail(upload("sample.png", "image/png")) }.to raise_error(HotCell::TransientFailure)
    ensure
      HotCell.root = cell_root
    end
  end
end
