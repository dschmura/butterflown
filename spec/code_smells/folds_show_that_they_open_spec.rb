require "rails_helper"

# A <summary> laid out with flex loses the browser's own triangle, so nothing says it opens.
RSpec.describe "Code smell: a flex <summary> with nothing to show it opens" do
  def signs = /fold_chevron|chevron_down|<svg/

  # One is drawn as the empty box it opens into; the other ends in the word "Change".
  def shown_otherwise
    %w[
      app/views/settings/notification_preferences/_timezone_surface.html.erb
      app/views/workspaces/memories/_comment_form.html.erb
    ]
  end

  it "carries a chevron of its own" do
    bare = (Dir["app/views/**/*.erb", base: Rails.root] - shown_otherwise).flat_map do |file|
      Rails.root.join(file).read.scan(/<summary\b.*?<\/summary>/m).grep(/\bclass="[^"]*\b(?:inline-)?flex\b/).grep_v(signs)
        .map { |summary| "#{file}: #{summary.squish.truncate(90)}" }
    end

    expect(bare).to be_empty, "Add `<%= fold_chevron %>` to:\n#{bare.join("\n")}"
  end
end
