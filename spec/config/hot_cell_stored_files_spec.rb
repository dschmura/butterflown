require "rails_helper"

# The stored files operations through a real Hot Cell spawned as its own process, as spec/config/hot_cell_active_storage_spec.rb does.
RSpec.describe "Stored files through a Hot Cell" do
  include HotCellProcess

  def extract(name)
    File.open(Rails.root.join("spec/fixtures/files/stored_files", name), "rb") { |io| StoredFile::Details.extract(io, filename: name) }
  end

  before(:all) do
    @saved_root = HotCell.root
    @root = Dir.mktmpdir("hotcell", "/tmp")
    @pid = spawn_cell(@root)
    HotCell.root = @root
  end

  after(:all) do
    HotCell.root = @saved_root
    stop_cell(@pid)
    FileUtils.rm_rf(@root) if @root
  end

  it "reads a photo's details in the cell, and never its camera" do
    performed = []
    subscriber = ActiveSupport::Notifications.subscribe("perform.hot_cell") { |*, payload| performed << payload[:operation] }

    details = extract("details.jpg")

    ActiveSupport::Notifications.unsubscribe(subscriber)
    expect(performed).to eq([ "stored_files.details.exiftool" ])
    expect(details).to include("taken_at" => "2024-06-15T14:30:00+02:00", "title" => "Harbour at dusk", "gps_latitude" => 12.5)
    expect(details.values.flatten.map(&:to_s)).not_to include("TestCam", "SN-0001")
  end

  it "refuses every payload option, so a client cannot choose exiftool's arguments" do
    target = File.join(@root, "written")
    File.open(Rails.root.join("spec/fixtures/files/stored_files/details.jpg"), "rb") do |source|
      [ [ "o", target ], [ "w", target ], [ "if", "1" ], [ "tagsFromFile", "x" ], [ "-o", target ] ].each do |option|
        expect { StoredFiles::HotCell::Details::Exiftool.perform_in_hotcell([ source ], [], tags: option) }.to raise_error(HotCell::PermanentFailure)
      end
    end
    expect(Dir.children(@root).grep(/written/)).to eq([])
  end

  def header(path) = File.open(path, "rb") { |source| StoredFiles::HotCell::Images::Header.perform_in_hotcell([ source ], []).to_h.transform_keys(&:to_s) }

  it "reads an image's size and whether it has alpha from its header in the cell" do
    transparent = header(Rails.root.join("spec/fixtures/files/stored_files/alpha.png"))
    photo = header(Rails.root.join("spec/fixtures/files/stored_files/gps.jpg"))

    expect(transparent).to include("has_alpha" => true)
    expect(photo).to eq("width" => 1600, "height" => 1200, "has_alpha" => false, "pages" => 1)
  end

  it "refuses every payload option to the header read" do
    File.open(Rails.root.join("spec/fixtures/files/stored_files/gps.jpg"), "rb") do |source|
      expect { StoredFiles::HotCell::Images::Header.perform_in_hotcell([ source ], [], access: "random") }.to raise_error(HotCell::PermanentFailure)
    end
  end

  it "cleans an image without alpha to JPEG in the cell, whatever format it arrived as" do
    allow(ActiveStorage).to receive(:variant_transformer).and_return(ActiveStorage::HotCell::Client::Transformers::Image::Vips)
    performed = []
    subscriber = ActiveSupport::Notifications.subscribe("perform.hot_cell") { |*, payload| performed << payload[:operation] }

    cleaned = File.open(Rails.root.join("spec/fixtures/files/hotcell/sample.png"), "rb") { |io| StoredFile::Cleaning.clean_image(io) }

    ActiveSupport::Notifications.unsubscribe(subscriber)
    expect(performed).to eq([ "stored_files.images.header", "active_storage.transformers.image.vips" ])
    expect([ cleaned.content_type, cleaned.width, cleaned.height ]).to eq([ "image/jpeg", 16, 16 ])
  end

  it "draws an SVG to a PNG in the cell, leaving the app's own SVG loader blocked" do
    svg = %(<svg xmlns="http://www.w3.org/2000/svg" width="64" height="32"><rect width="64" height="32" fill="blue"/></svg>)
    allow(StoredFiles::HotCell::Svg::Draw).to receive(:enabled?).and_return(true)
    performed = []
    subscriber = ActiveSupport::Notifications.subscribe("perform.hot_cell") { |*, payload| performed << payload[:operation] }

    cleaned = StoredFile::SvgDrawing.draw(StringIO.new(svg))

    ActiveSupport::Notifications.unsubscribe(subscriber)
    expect(performed).to eq([ "stored_files.svg.draw" ])
    expect(cleaned).to have_attributes(content_type: "image/png", width: 64, height: 32)
    expect { Vips::Image.new_from_buffer(svg, "") }.to raise_error(Vips::Error)
  end
end
