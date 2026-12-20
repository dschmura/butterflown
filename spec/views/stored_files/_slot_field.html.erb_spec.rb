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

  it "gives each slot's input its own id, from the url, and the button the label in its name" do
    render inline: "<%= render 'stored_files/slot_field', url: '/a/slots/cover', label: 'Фото' %><%= render 'stored_files/slot_field', url: '/a/slots/banner', label: 'Фото' %>"

    ids = Capybara.string(rendered).all("input[type='file']").map { it[:id] }
    expect(ids.uniq.size).to eq(2)
    expect(ids).to all(match(/slot_file_\w+/))
    expect(rendered).to have_button("#{I18n.t('stored_files.slot_field.submit')} Фото", count: 2)
  end

  it "lists a set's labels beside the file, and no label first" do
    render partial: "stored_files/slot_field", locals: { url: "/a/slots/photos", label: "Photos", labels: { "front" => "Front cover" } }

    expect(rendered).to have_select("Label", options: [ "No label", "Front cover" ], selected: "No label")
  end

  it "takes an id when the caller gives one" do
    render partial: "stored_files/slot_field", locals: { url: "/a/slots/cover", label: "Cover", id: "cover_file" }

    expect(rendered).to have_css("input#cover_file[type='file']")
  end
end
