require "rails_helper"

RSpec.describe "stored_files/_slot_field.html.erb", type: :view do
  it "posts a multipart form with one labelled file input to the slot's upload route" do
    render partial: "stored_files/slot_field", locals: { url: "/test_holders/acme/test_holders/1/slots/picture", label: "Picture", accept: "image/*" }

    expect(rendered).to have_css("form[action='/test_holders/acme/test_holders/1/slots/picture'][method='post'][enctype='multipart/form-data']")
    expect(rendered).to have_field("Picture", type: "file")
    expect(rendered).to have_css("input[type='file'][accept='image/*']")
    expect(rendered).to have_button(I18n.t("stored_files.slot_field.submit"))
  end

  it "takes any type when none is named" do
    render partial: "stored_files/slot_field", locals: { url: "/slots/picture", label: "Picture" }

    expect(rendered).to have_css("input[type='file']:not([accept])")
  end
end
