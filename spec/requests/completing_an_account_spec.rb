require "rails_helper"

# Magic-link sign-up asks for the code of conduct on its own form; an account from Google or GitHub is asked
# here, before it can do anything. See /docs/developer/joining.
RSpec.describe "Completing an account made through Google or GitHub", type: :request, taking_part: true do
  before do
    allow(Rails.configuration.x.signup).to receive(:mode).and_return(:open)
    OmniAuth.config.mock_auth[:google_oauth2] = OmniAuth::AuthHash.new(
      provider: "google", uid: "77", info: { email: "rosa@example.com", first_name: "Rosa", last_name: "Lind" },
      credentials: { token: "t", refresh_token: "r", expires_at: 1.hour.from_now.to_i }
    )
  end

  def t(key, **options) = I18n.t("account_completions.#{key}", **options)

  def rosa = User.find_by!(email_address: "rosa@example.com")

  it "sends a new account to the step from anywhere, with its names from the provider" do
    get "/auth/google_oauth2/callback"
    follow_redirect!

    expect(response).to redirect_to(account_completion_path)
    follow_redirect!
    expect(parsed_page.at_css("h1").text).to eq(t("show.title"))
    expect(parsed_page.at_css("input[name='user[first_name]']")["value"]).to eq("Rosa")
    expect(parsed_page.at_css("input[type=checkbox][name='user[code_of_conduct]']")).to be_present
    expect(parsed_page.at_css("a[href='#{code_of_conduct_path}'][target=_blank]")).to be_present

    get edit_settings_profile_path
    expect(response).to redirect_to(account_completion_path)
    patch settings_preferences_timezone_path, params: { timezone: "Europe/London" }, as: :json
    expect(response).to have_http_status(:forbidden)
  end

  it "asks for the tick, then records the agreement and lets them on to where they were going" do
    get "/auth/google_oauth2/callback"
    get edit_settings_profile_path

    patch account_completion_path, params: { user: { first_name: "Rosa", last_name: "Lind" } }
    expect(response).to have_http_status(:unprocessable_content)
    expect(parsed_page.css("[data-slot='error-summary'] li").map { |item| item.text.strip })
      .to eq([ I18n.t("activerecord.errors.models.user.attributes.code_of_conduct.accepted") ])
    expect(rosa).to be_awaiting_completion

    patch account_completion_path, params: { user: { first_name: "Rosie", last_name: "Lind", code_of_conduct: "1" } }

    expect(response).to redirect_to(edit_settings_profile_path)
    expect(flash[:notice]).to eq(t("update.completed"))
    expect(rosa).to have_attributes(awaiting_completion: false, first_name: "Rosie")
    expect(rosa.code_of_conduct_acceptances.sole).to have_attributes(workspace_id: nil, version: CodeOfConduct::VERSION)
    get home_path
    expect(response).to have_http_status(:ok)
  end

  it "still lets them read the code of conduct, and sign out" do
    get "/auth/google_oauth2/callback"

    get code_of_conduct_path
    expect(response).to have_http_status(:ok)
    delete session_path

    expect(response).to redirect_to(new_session_path)
  end

  it "leaves accounts that already exist alone, and sends a finished one on" do
    member = create(:user)
    sign_in(member)

    get home_path
    expect(response).to have_http_status(:ok)
    get account_completion_path
    expect(response).to redirect_to(home_path)
  end
end
