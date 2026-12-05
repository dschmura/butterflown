require "rails_helper"

# Butterflown's own words on the template's code of conduct page; spec/requests/code_of_conduct_spec.rb covers agreeing.
RSpec.describe "The code of conduct's words", type: :request, taking_part: true do
  before { allow(Rails.configuration.x.code_of_conduct).to receive(:required).and_return(true) }

  it "is open to anyone, so an invitee can read it before they have an account" do
    get code_of_conduct_path

    expect(response).to have_http_status(:ok)
    expect(parsed_page.at_css("h1").text).to eq(I18n.t("code_of_conducts.show.heading", app_name: I18n.t("application.name")))
    expect(parsed_page.css("ol li").first.text).to eq(Nokogiri::HTML.fragment(I18n.t("code_of_conducts.show.commitments.items_html").first).text)
    expect(parsed_page.text).to include(I18n.t("code_of_conducts.show.revised", date: I18n.l(Date.new(2026, 11, 30), format: :long)))
  end

  it "says mentions work as the app does: each person approves them first or lets their name show (Q128)" do
    get code_of_conduct_path

    mention = parsed_page.css("section[aria-labelledby=coc-stories] li").first.text
    expect(mention).to eq(Nokogiri::HTML.fragment(I18n.t("code_of_conducts.show.stories.items_html").first).text)
    expect(I18n.t("code_of_conducts.show.stories.items_html").first).not_to include("decides whether to accept")
  end

  it "names the operator's contact from configuration, as a link" do
    allow(Rails.configuration.x.operator).to receive(:contact).and_return("conduct@example.com")

    get code_of_conduct_path

    expect(parsed_page.at_css("a[href='mailto:conduct@example.com']").text).to eq("conduct@example.com")
  end

  it "links a web address as it is" do
    allow(Rails.configuration.x.operator).to receive(:contact).and_return("https://help.example.com/conduct")

    get code_of_conduct_path

    expect(parsed_page.at_css("a[href='https://help.example.com/conduct']")).to be_present
  end

  it "says where to turn when no contact is configured, and never shows a placeholder" do
    allow(Rails.configuration.x.operator).to receive(:contact).and_return(nil)

    get code_of_conduct_path

    expect(parsed_page.text).to include(I18n.t("code_of_conducts.show.no_contact", app_name: I18n.t("application.name")))
    expect(parsed_page.text).not_to include("configuration")
  end

  it "shows a contact that is neither an email nor a web address as words, never as a link" do
    allow(Rails.configuration.x.operator).to receive(:contact).and_return("javascript:alert(1)")

    get code_of_conduct_path

    expect(parsed_page.css("#coc-contact ~ p a, section[aria-labelledby=coc-contact] a")).to be_empty
    expect(parsed_page.at_css("section[aria-labelledby=coc-contact]").text).to include("javascript:alert(1)")
  end
end
