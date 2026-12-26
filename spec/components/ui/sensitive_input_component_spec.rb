# frozen_string_literal: true

require "rails_helper"

RSpec.describe UI::SensitiveInputComponent, type: :component do
  def render_key(**options)
    render_inline(described_class.new(name: "service[api_key]", label: "API key", **options))
  end

  it "is a masked field with a real label, which the browser keeps to itself" do
    render_key(value: "example-key")

    expect(page).to have_field("API key", type: "password", with: "example-key")
    expect(page).to have_css("input[name='service[api_key]'][autocomplete='off'][spellcheck='false']")
  end

  it "names its button by what it will do, and hides it until it can do it" do
    render_key

    show = I18n.t!("modelrails_ui.sensitive_input.show")
    name = I18n.t!("modelrails_ui.sensitive_input.button_label", action: show, label: "API key")
    expect(page).to have_css("[data-sensitive-input-show-label-value='#{name}']")
    expect(page).to have_css("button[hidden][aria-controls='service_api_key']", visible: :all, count: 1)
  end

  it "adds a copy button only when asked" do
    render_key(copyable: true)

    copy = I18n.t!("modelrails_ui.copy.action")
    name = I18n.t!("modelrails_ui.sensitive_input.button_label", action: copy, label: "API key")
    expect(page).to have_css("button[hidden][aria-label='#{name}']", visible: :all)
  end

  it "takes its name, hint and error from the form field around it" do
    render_key(id: "key", label_hidden: true, describedby: "key-hint", invalid: true, required: true)

    expect(page).to have_no_css("label")
    expect(page).to have_css("input#key[aria-label='API key'][aria-describedby='key-hint'][aria-invalid='true'][required]")
  end

  it "stays masked whatever type it is given" do
    render_key(type: "text")

    expect(page).to have_field("API key", type: "password")
  end

  it "refuses a blank name or label" do
    expect { render_key(name: "") }.to raise_error(ArgumentError, /name: can't be blank/)
    expect { render_key(label: " ") }.to raise_error(ArgumentError, /label: can't be blank/)
  end
end
