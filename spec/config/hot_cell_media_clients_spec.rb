require "rails_helper"

# The app's clients for the media cell and the cell's operations name each other; /docs/developer/stored-files.
RSpec.describe "The media cell's clients" do
  def served_operations
    Dir[Rails.root.join("hotcell/media/operations/*.rb")].flat_map { File.read(it).scan(/^\s*operation "([^"]+)"/).flatten }
  end

  def media_clients
    Dir[Rails.root.join("app/lib/stored_files/hot_cell/**/*.rb")].filter_map do |file|
      source = File.read(file)
      source.scan(/^\s*operation "([^"]+)"/).flatten.first if source.include?('hotcell "media"')
    end
  end

  it "name exactly the operations the media cell serves" do
    expect(media_clients).to match_array(served_operations)
    expect(served_operations).to match_array(%w[stored_files.media.probe stored_files.media.ffmpeg])
  end

  it "resolve through the registered media cell, off until a root is set" do
    clients = [ StoredFiles::HotCell::Media::Probe, StoredFiles::HotCell::Media::Ffmpeg ]

    expect(clients.map { [ it.cell.name, it.operation, it.enabled? ] }).to eq([
      [ "media", "stored_files.media.probe", false ], [ "media", "stored_files.media.ffmpeg", false ]
    ])
  end

  it "wait 900 seconds, longer than the 896 the cell takes to answer" do
    expect(HotCell.cell("media").timeout).to eq(900)
  end

  it "are registered by the initializer beside the image cell" do
    expect(Rails.root.join("config/initializers/hotcell.rb").read).to include('HotCell.register "active_storage"', 'HotCell.register "media", timeout: 900')
  end
end
