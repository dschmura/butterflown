require "rails_helper"
require "hot_cell/server"

# The cell's side of the stored files operations, run in this process; exiftool's output is stubbed at the tool boundary.
RSpec.describe "The stored files operations" do
  def operation_source = Rails.root.join("hotcell/operations/stored_files.rb").read

  def operation
    require Rails.root.join("hotcell/operations/stored_files.rb").to_s
    StoredFilesDetailsExiftool
  end

  def run_with_output(output)
    instance = operation.new
    allow(instance).to receive(:run_tool).and_return(HotCell::Operation::ToolResult.new(instance_double(Process::Status, success?: true, exitstatus: 0), output, ""))
    File.open(Rails.root.join("spec/fixtures/files/stored_files/details.jpg"), "rb") do |file|
      instance.perform([ instance_double(HotCell::Descriptor, fd_path: file.path, to_io: file) ], [])
    end
  end

  it "reads exactly the tags the app names" do
    cell_tags = operation_source[/TAGS = %w\[(.*?)\]/m, 1].split

    expect(cell_tags).to match_array(StoredFile::Details::TAGS)
  end

  it "answers unreadable input, not a crash, when exiftool prints an empty list" do
    expect { run_with_output("[]") }.to raise_error(HotCell::UnreadableInput)
  end

  it "answers the first object without its source path" do
    expect(run_with_output('[{"SourceFile": "/dev/fd/3", "File:ImageWidth": 5}]')).to eq("File:ImageWidth" => 5)
  end

  def header_of(name, **options)
    require Rails.root.join("hotcell/operations/stored_files.rb").to_s
    File.open(Rails.root.join("spec/fixtures/files/stored_files", name), "rb") do |file|
      StoredFilesImagesHeader.new.perform([ instance_double(HotCell::Descriptor, fd_path: file.path, to_io: file) ], [], **options)
    end
  end

  it "answers an image's size and whether it has alpha from its header" do
    expect(header_of("alpha.png")).to include(has_alpha: true)
    expect(header_of("gps.jpg")).to eq(width: 1600, height: 1200, has_alpha: false)
  end

  it "answers unreadable input when asked with options" do
    expect { header_of("gps.jpg", access: "random") }.to raise_error(HotCell::UnreadableInput)
  end
end
