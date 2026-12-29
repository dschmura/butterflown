# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Code block component", type: :system do
  def focused_name = cdp_evaluate("document.activeElement.ariaLabel")
  def scrolled = page.evaluate_script("document.activeElement.scrollLeft")

  %w[default titled_with_a_long_line diff plain_output].each do |scenario|
    it "#{scenario} passes AAA in both themes" do
      visit "/rails/view_components/ui/code_block_component/#{scenario}"

      expect(page).to have_css("pre > code")
      expect_aaa_in_both_themes(include: [ "body" ])
    end
  end

  it "scrolls a long line with the arrow keys, and Tab goes on" do
    page.current_window.resize_to(400, 800)
    visit "/rails/view_components/ui/code_block_component/titled_with_a_long_line"
    add_a_button_after_everything

    cdp_press("Tab")
    expect(focused_name).to eq("Copy config/routes.rb")
    cdp_press("Tab")
    expect(focused_name).to eq("config/routes.rb")
    expect(scrolled).to eq(0)

    cdp_press("ArrowRight")

    page.document.synchronize(5, errors: [ Capybara::ExpectationNotMet ]) do
      raise Capybara::ExpectationNotMet, "the code did not scroll" unless scrolled.positive?
    end
    expect(page.evaluate_script("document.scrollingElement.scrollWidth <= window.innerWidth")).to be(true)
    expect(focused_text_after("Tab")).to eq([ "After" ])
  end

  it "copies the code from the keyboard, and says so" do
    visit "/rails/view_components/ui/code_block_component/default"
    answer_clipboard_with("resolve()")

    cdp_press("Tab")
    cdp_press("Enter")

    expect(page).to have_css("[role='status']", exact_text: I18n.t!("modelrails_ui.copy.copied", label: "code"))
    expect(page.evaluate_script("window.copied")).to eq([ <<~RUBY ])
      # Everyone who hasn't answered yet
      def waiting(limit: 20)
        invitations.where(answered_at: nil).limit(limit)
      end
    RUBY
  end

  it "says what to do when the copy fails" do
    visit "/rails/view_components/ui/code_block_component/default"
    answer_clipboard_with("reject(new Error('denied'))")

    click_button "Copy code"

    expect(page).to have_css("[role='alert']", exact_text: I18n.t!("modelrails_ui.code_block.copy_failed", label: "code"))
  end
end
