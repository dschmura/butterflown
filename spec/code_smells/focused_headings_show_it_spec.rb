require "rails_helper"

# A heading the page puts the keyboard on says where the reader landed, so it shows the ring any control does.
RSpec.describe "Code smell: a heading that takes focus without the app's ring" do
  it "carries focus-ring" do
    bare = Dir[Rails.root.join("app/views/**/*.erb")].flat_map do |file|
      File.read(file).scan(/(?:<h[1-6]\b|<%= tag\.h[1-6]\b).*?%?>/m).grep(/tabindex/).grep_v(/focus-ring/)
        .map { |heading| "#{Pathname(file).relative_path_from(Rails.root)}: #{heading.squish.truncate(90)}" }
    end

    expect(bare).to be_empty, "Add `rounded-md focus-ring` to:\n#{bare.join("\n")}"
  end
end
