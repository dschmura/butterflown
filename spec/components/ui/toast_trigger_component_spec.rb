# frozen_string_literal: true

require "rails_helper"

RSpec.describe UI::ToastTriggerComponent, type: :component do
  def render_trigger(text = "When is the tour?", **options)
    render_inline(described_class.new(template: "tour-toast", region: "toast-pills", **options)) { text }
  end

  it "is a button that knows the toast to copy and the region it goes in" do
    render_trigger

    expect(page).to have_button("When is the tour?", type: "button")
    expect(page).to have_css("button[data-action='toast-trigger#show'][data-toast-trigger-template-value='tour-toast']" \
                             "[data-toast-trigger-region-value='toast-pills']")
  end

  it "takes the options of a button" do
    render_trigger(id: "tour", variant: :outline, tone: :neutral)

    expect(page).to have_css("button#tour.btn-secondary")
  end

  it "runs your controller and action beside its own" do
    render_trigger(data: { controller: "shop", action: "click->shop#count" })

    expect(page).to have_css("button[data-controller='toast-trigger shop'][data-action='toast-trigger#show click->shop#count']")
  end

  it "refuses a blank template or region" do
    expect { render_trigger(template: " ") }.to raise_error(ArgumentError, /template: can't be blank/)
    expect { render_trigger(region: nil) }.to raise_error(ArgumentError, /region: can't be blank/)
  end

  it "needs text, or a name of its own" do
    expect { render_trigger(" ") }.to raise_error(ArgumentError, /needs text/)

    render_trigger(" ", "aria-label": "Tour dates")

    expect(page).to have_css("button[aria-label='Tour dates']")
  end
end
