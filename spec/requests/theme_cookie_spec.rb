require "rails_helper"

RSpec.describe "The theme cookie", type: :request do
  def rendered_theme
    Capybara.string(response.body).find("html", visible: :all)["data-theme-theme-value"]
  end

  # A raw header: the cookie jar would escape the "%" and the app would read it back as text.
  def invalid_utf8_theme_cookie = { "Cookie" => "theme=%FC" }

  it "renders the page with the fallback theme when the cookie holds a byte that isn't UTF-8" do
    get new_session_path, headers: invalid_utf8_theme_cookie

    expect(response).to have_http_status(:ok)
    expect(rendered_theme).to eq("system")
  end

  it "renders the page with the fallback theme when the cookie names no theme" do
    cookies[:theme] = "chartreuse"

    get new_session_path

    expect(rendered_theme).to eq("system")
  end

  it "falls back to the saved preference when the cookie names no theme" do
    user = create(:user)
    user.create_preferences!(theme: "dark")
    sign_in(user)

    cookies[:theme] = "chartreuse"

    get settings_sessions_path

    expect(rendered_theme).to eq("dark")
  end

  it "signs in with a cookie holding a byte that isn't UTF-8, leaving the saved theme alone" do
    user = create(:user)
    user.create_preferences!(theme: "dark")

    post magic_link_callback_session_path(MagicLinkToken.create_for_email(user.email_address)),
      headers: invalid_utf8_theme_cookie

    expect(response).to redirect_to(root_path)
    expect(user.preferences.reload.theme).to eq("dark")
  end

  it "keeps a theme the cookie names" do
    cookies[:theme] = "dark"

    get new_session_path

    expect(rendered_theme).to eq("dark")
  end
end
