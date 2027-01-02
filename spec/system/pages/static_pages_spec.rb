require "rails_helper"

RSpec.describe "Static pages", type: :system do
  describe "home page" do
    it "displays the hero title" do
      visit root_path

      expect(page).to have_text(I18n.t("pages.home.hero.title"))
    end

    it "displays the hero subtitle" do
      visit root_path

      expect(page).to have_text(I18n.t("pages.home.hero.subtitle"))
    end

    it "has call-to-action buttons when signups are open" do
      stub_signup_mode(:open)
      visit root_path

      expect(page).to have_link(I18n.t("pages.home.hero.cta_primary"))
      expect(page).to have_link(I18n.t("pages.home.hero.cta_secondary"))
    end

    it "displays feature cards" do
      visit root_path

      expect(page).to have_text(I18n.t("pages.home.features.share.title"))
      expect(page).to have_text(I18n.t("pages.home.features.audience.title"))
      expect(page).to have_text(I18n.t("pages.home.features.invitation.title"))
    end
  end

  describe "about page" do
    it "displays the page title" do
      visit page_path(:about)

      expect(page).to have_text(I18n.t("pages.about.hero.title"))
    end

    it "displays the mission" do
      visit page_path(:about)

      expect(page).to have_text(I18n.t("pages.about.mission.title"))
    end

    it "lists key features" do
      visit page_path(:about)

      expect(page).to have_text(I18n.t("pages.about.features.title"))
    end
  end

  describe "privacy page" do
    it "displays the page title" do
      visit page_path(:privacy)

      expect(page).to have_text(I18n.t("pages.privacy.title"))
    end

    it "has policy sections" do
      visit page_path(:privacy)

      expect(page).to have_text(I18n.t("pages.privacy.collection.title"))
      expect(page).to have_text(I18n.t("pages.privacy.usage.title"))
      expect(page).to have_text(I18n.t("pages.privacy.security.title"))
    end
  end

  describe "contact page" do
    it "heads the page with the hero title" do
      visit page_path(:contact)

      expect(page).to have_selector(:element, "h1", exact_text: I18n.t("pages.contact.hero.title"))
    end

    it "displays contact methods" do
      visit page_path(:contact)

      expect(page).to have_text(I18n.t("pages.contact.methods.title"))
    end

    it "takes questions and bug reports by email, and sends nobody to GitHub" do
      visit page_path(:contact)

      within("main") do
        expect(page).to have_text(I18n.t("pages.contact.methods.email.address"), count: 2)
        expect(page).to have_no_text("GitHub")
      end
    end
  end

  describe "post-navigation focus" do
    it "moves focus to #main-content after a Turbo Drive navigation" do
      visit new_session_path
      click_link I18n.t("footer.about") # destination has no autofocused field

      expect(page).to have_css("#main-content:focus")
    end
  end

  describe "accessibility (axe-core)" do
    %w[home about privacy contact].each do |page_name|
      it "#{page_name} page passes automated accessibility checks (light + dark)" do
        axe_options = { runOnly: { type: "tag", values: [ "wcag2aaa" ] } }
        path = page_name == "home" ? root_path : page_path(page_name)
        visit path

        expect_aaa_in_both_themes(axe_options)
      end
    end
  end
end
