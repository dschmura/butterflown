require "rails_helper"

# The .btn-text doctrine (#772). Underline is reserved for in-prose links, so
# it means "link" again: .prose a keeps its underline on hover and only deepens
# text-decoration-color, while .btn-text — used on 17 buttons and 7 links, so
# never a link signal in the first place — carries none. Its hover cue is a
# tinted background per tone, matching .btn-text-icon, which dropped the
# underline for its own reasons in #760.
#
# The rest-state affordance for a tone-less .btn-text is adjacency: every call
# site is a de-emphasized action sitting beside a primary button ("Cancel",
# "Skip", "Dismiss"). That argument holds in an action row and nowhere else,
# which is what the second example fences.
RSpec.describe "btn-text is action-row-only" do
  def application_css = File.read(Rails.root.join("app/assets/tailwind/application.css"))

  # Walk from `.btn-text {` to its matching close brace. Matching on the exact
  # declaration string keeps `.btn-text-icon {` out of the result. Comments are
  # stripped so these assertions read DECLARATIONS — otherwise a comment that
  # merely names the affordance it dropped fails the rule that dropped it.
  def rule_block(css, selector)
    start = css.index("#{selector} {")
    return nil unless start

    i = css.index("{", start)
    block_start = i
    depth = 0
    loop do
      case css[i]
      when "{" then depth += 1
      when "}" then depth -= 1
      end
      break if depth.zero?
      i += 1
    end
    css[block_start..i].gsub(%r{/\*.*?\*/}m, "")
  end

  describe "the .btn-text rule" do
    it "is found, so the absence assertions below scan something real" do
      # Positive control: a renamed class would turn each "does not contain" below into a pass on nil.
      block = rule_block(application_css, ".btn-text")

      expect(block).to include("focus-ring")
    end

    it "does not underline" do
      block = rule_block(application_css, ".btn-text")

      expect(block).not_to include("underline"),
        "`.btn-text` declares an underline again. Underline is reserved for " \
        "in-prose links (#772) — it is the one affordance that distinguishes a " \
        "link from a button, and .btn-text is used for both."
    end

    it "carries a hover cue that is not the removal of an underline" do
      # hover:no-underline was a latent 1.4.1: in prose it strips the only non-color affordance on hover.
      block = rule_block(application_css, ".btn-text")

      expect(block).not_to include("hover:no-underline")
      expect(block).to include("hover:bg-"),
        "`.btn-text` needs a visible hover cue. With the underline gone, a " \
        "tinted background is the affordance — the same one .btn-text-icon uses."
    end
  end

  it "is never used in prose content" do
    prose_sources = Dir[Rails.root.join("app/docs/**/*.md")]
    expect(prose_sources).not_to be_empty, "no prose sources found to scan — the guard would pass vacuously"

    offenders = prose_sources.select { |path| File.read(path).include?("btn-text") }

    expect(offenders).to be_empty,
      "btn-text appears in prose:\n  " \
      "#{offenders.map { |p| Pathname.new(p).relative_path_from(Rails.root) }.join("\n  ")}\n" \
      "`.btn-text` is an action-row utility — its rest-state affordance is sitting " \
      "beside a primary button. Dropped into a paragraph it is indistinguishable " \
      "from body text until hovered. Use a plain link in prose; .prose a styles it."
  end

  describe "a .btn-text with no color of its own" do
    # Each sits beside a primary or secondary button. Look at the page before adding one here.
    def beside_a_real_button
      %w[
        code_of_conducts/show
        email_verifications/show
        invitation_blocks/show
        magic_link_callbacks/confirm
        onboarding/teams/new
        settings/connected_account_verifications/show
        shared/_form_draft_notice
        shared/_pending_join_banner
        workspaces/memories/_add_menu
      ]
    end

    def plain_text_button?(source)
      source.gsub(/<%#.*?%>/m, "").scan(/"[^"]*"|'[^']*'/).any? do |string|
        string.match?(/\bbtn-text(?!-)/) && !string.match?(/\bbtn-text-(interactive|danger|success)\b/)
      end
    end

    def views = Dir[Rails.root.join("app/views/**/*.erb")].index_by { |path| path[%r{app/views/(.+?)\.}, 1] }

    it "is told from one with a color, and from a comment" do
      expect(plain_text_button?('class: "btn-text text-sm"')).to be(true)
      expect(plain_text_button?('class: "btn-text btn-text-danger text-sm"')).to be(false)
      expect(plain_text_button?('class: "btn-text-icon px-2"')).to be(false)
      expect(plain_text_button?('<%# once "btn-text" %>')).to be(false)
    end

    it "only appears where a primary or secondary button is beside it" do
      found = views.select { |_, path| plain_text_button?(File.read(path)) }.keys

      expect(found).to match_array(beside_a_real_button),
        "Not on the list: #{(found - beside_a_real_button).join(", ").presence || "none"}. " \
        "On the list but gone: #{(beside_a_real_button - found).join(", ").presence || "none"}.\n" \
        "Alone, a plain `btn-text` looks like a heading and nobody presses it. Use `btn-primary` or " \
        "`btn-secondary`, or add `btn-text-interactive`. List it only if it sits beside a real button."
    end

    it "has that button in every view on the list" do
      without = beside_a_real_button.reject { |view| File.read(views.fetch(view)).match?(/\bbtn-(primary|secondary)\b/) }

      expect(without).to be_empty
    end
  end
end
