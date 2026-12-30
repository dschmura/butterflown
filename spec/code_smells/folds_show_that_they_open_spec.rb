require "rails_helper"

# A <summary> laid out with flex loses the browser's own triangle, so nothing says it opens.
RSpec.describe "Code smell: a flex <summary> with nothing to show it opens" do
  def signs = /fold_chevron|chevron_down|<svg|underline|list-none/

  it "carries a chevron of its own" do
    bare = Dir[Rails.root.join("app/views/**/*.erb")].flat_map do |file|
      File.read(file).scan(/<summary\b.*?<\/summary>/m).grep(/\bclass="[^"]*\b(?:inline-)?flex\b/).grep_v(signs)
        .map { |summary| "#{Pathname(file).relative_path_from(Rails.root)}: #{summary.squish.truncate(90)}" }
    end

    expect(bare).to be_empty, "Add `<%= fold_chevron %>` to:\n#{bare.join("\n")}"
  end
end
