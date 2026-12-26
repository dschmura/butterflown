# frozen_string_literal: true

require "rails_helper"

RSpec.describe UI::DeferredComponent, type: :component do
  def render_visits(**options, &block)
    render_inline(described_class.new(id: "visits", src: "/visits", **options), &block)
  end

  it "is a frame that loads when it scrolls into view, or with the page if you ask" do
    render_visits
    expect(page).to have_css("turbo-frame#visits[src='/visits'][loading='lazy']")

    render_visits(loading: :eager)
    expect(page).to have_css("turbo-frame#visits[loading='eager']")
  end

  it "holds the place with a skeleton until you give a placeholder of your own" do
    render_visits
    expect(page).to have_css("turbo-frame > [aria-hidden='true']", visible: :all)

    render_visits { "Counting visits" }
    expect(page).to have_css("turbo-frame", exact_text: "Counting visits")
    expect(page).to have_no_css("turbo-frame > *", visible: :all)
  end

  # The controller knows by this comment that an answer brought only the placeholder back.
  it "marks the placeholder, whoever wrote it" do
    [ nil, proc { "Counting visits" } ].each do |placeholder|
      render_visits(&placeholder)

      expect(page.find("turbo-frame").native.children.first.to_html).to eq("<!--deferred-placeholder-->")
    end
  end

  # A screen reader only announces a region that was there, empty, before the words came.
  it "starts with empty live regions and the button out of sight" do
    render_visits

    expect(page).to have_css("[role='status']", exact_text: "", visible: :all)
    expect(page).to have_css("[role='alert']", exact_text: "", visible: :all)
    expect(page).to have_css("button[hidden]", exact_text: I18n.t!("modelrails_ui.deferred.retry"), visible: :all)
  end

  it "links to the address when JavaScript is off" do
    render_visits

    expect(page).to have_css("noscript a[href='/visits']", exact_text: I18n.t!("modelrails_ui.deferred.open"))
  end

  it "runs your controller and action beside its own" do
    render_visits(data: { controller: "shop", action: "turbo:frame-load->shop#count" })

    wrapper = page.find("#visits-section")
    expect(wrapper["data-controller"].split).to eq(%w[deferred shop])
    expect(wrapper["data-action"].split).to include("turbo:frame-load->deferred#loaded", "turbo:frame-load->shop#count")
  end

  it "refuses a blank id or address, and an unknown way to load" do
    expect { render_visits(id: " ") }.to raise_error(ArgumentError, /id: can't be blank/)
    expect { render_visits(src: nil) }.to raise_error(ArgumentError, /src: can't be blank/)
    expect { render_visits(loading: :later) }.to raise_error(ArgumentError, /:lazy, :eager/)
  end
end
