require "rails_helper"

# Each notifications doc is served at its own audience URL, and the /docs index lists only
# the one for the reader's mode (user_mode_resolver in config/initializers/markdowndocs.rb).
RSpec.describe "Docs notifications audience", type: :request do
  def sign_in_reader_in_mode(docs_mode)
    reader = create(:user)
    reader.create_preferences!(docs_mode: docs_mode)
    sign_in(reader)
  end

  def article_heading = Capybara.string(response.body).find("article h1").text

  def index_links = Capybara.string(response.body).all("a").map { |link| link.text.strip }

  it "serves the user doc at the user URL" do
    sign_in_reader_in_mode("user")

    get "/docs/user/notifications"

    expect(article_heading).to eq("Notifications")
  end

  it "serves the technical reference at the developer URL" do
    sign_in_reader_in_mode("developer")

    get "/docs/developer/notifications"

    expect(article_heading).to eq("Notifications — Technical Reference")
  end

  it "lists only the user notifications doc on a user-mode index" do
    sign_in_reader_in_mode("user")

    get "/docs"

    expect(index_links).to include("Notifications")
    expect(index_links).not_to include("Notifications — Technical Reference")
  end

  it "lists only the developer notifications doc on a developer-mode index" do
    sign_in_reader_in_mode("developer")

    get "/docs"

    expect(index_links).to include("Notifications — Technical Reference")
    expect(index_links).not_to include("Notifications")
  end
end
