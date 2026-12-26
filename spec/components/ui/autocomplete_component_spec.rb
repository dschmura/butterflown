# frozen_string_literal: true

require "rails_helper"

RSpec.describe UI::AutocompleteComponent, type: :component do
  def render_city(**options)
    render_inline(described_class.new(name: "trip[city]", label: "City", options: %w[Lisbon Oslo], **options))
  end

  it "is a labelled text field that sends its own text" do
    render_city(value: "Bergen")

    expect(page).to have_field("City", type: "text", with: "Bergen", count: 1)
    expect(page).to have_css("input", count: 1)
    expect(page).to have_css("input[name='trip[city]'][autocomplete='off']")
  end

  it "points the field at a closed list of the suggestions" do
    render_city

    expect(page).to have_css("input[role='combobox'][aria-expanded='false'][aria-controls='trip_city-list']")
    list = page.find("#trip_city-list[role='listbox'][aria-label='City'][hidden]", visible: :all)
    expect(list.all("[role='option']", visible: :all).map { |option| option.text(:all) }).to eq(%w[Lisbon Oslo])
  end

  it "has an empty status region, and the words to put in it" do
    render_city

    status = page.find("[role='status']", visible: :all)
    expect(status.text(:all)).to be_empty
    expect(status["data-one"]).to eq(I18n.t!("modelrails_ui.autocomplete.results_one"))
    expect(status["data-empty"]).to eq(I18n.t!("modelrails_ui.autocomplete.empty"))
  end

  it "takes its name, hint and error from the form field around it" do
    render_city(id: "city", label_hidden: true, describedby: "city-hint", invalid: true)

    expect(page).to have_no_css("label")
    expect(page).to have_css("input#city[aria-label='City'][aria-describedby='city-hint'][aria-invalid='true']")
  end

  it "sends anyone who passes values behind labels to combobox" do
    expect { render_city(options: [ [ "Oslo", 1 ] ]) }.to raise_error(ArgumentError, /Use `ui :combobox`/)
    expect { render_city(options: [ { value: 1, label: "Oslo" } ]) }.to raise_error(ArgumentError, /Use `ui :combobox`/)
  end

  it "refuses a blank name or label" do
    expect { render_city(name: "") }.to raise_error(ArgumentError, /name: can't be blank/)
    expect { render_city(label: " ") }.to raise_error(ArgumentError, /label: can't be blank/)
  end
end
