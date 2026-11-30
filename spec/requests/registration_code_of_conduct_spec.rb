require "rails_helper"

RSpec.describe "Agreeing to the code of conduct at sign-up", type: :request, taking_part: true do
  before { allow(Rails.configuration.x.signup).to receive(:mode).and_return(:open) }

  let(:token) { MagicLinkToken.create_for_email("rosa@example.com") }

  it "offers the code to read, beside the box to tick" do
    get magic_link_callback_path(token: token)

    box = parsed_page.at_css("input[type=checkbox][name='user[code_of_conduct]']")
    expect(box["aria-required"]).to eq("true")
    expect(parsed_page.at_css("a[href='#{code_of_conduct_path}']")).to be_present
  end

  it "makes no account until the box is ticked, and leaves the link usable" do
    expect {
      post magic_link_callback_path(token: token), params: { user: { first_name: "Rosa", last_name: "Lind" } }
    }.not_to change(User, :count)

    expect(response).to have_http_status(:unprocessable_content)
    expect(parsed_page.text).to include(I18n.t("activerecord.errors.models.user.attributes.code_of_conduct.accepted"))
    expect(MagicLinkToken.find_valid(token)).to be_present
  end

  it "records the agreement with the new account, outside any community" do
    post magic_link_callback_path(token: token), params: { user: { first_name: "Rosa", last_name: "Lind", code_of_conduct: "1" } }

    rosa = User.find_by!(email_address: "rosa@example.com")
    expect(rosa.code_of_conduct_acceptances.sole).to have_attributes(workspace: nil, version: CodeOfConduct::VERSION)
  end
end
