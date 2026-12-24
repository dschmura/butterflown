require "rails_helper"

RSpec.describe CdpHelpers, "#search_index_fetched?" do
  def helpers = Class.new { include CdpHelpers }.new

  def exchange(url:, response:)
    request = url && Struct.new(:url).new(url)
    Struct.new(:request, :response).new(request, response)
  end

  it "is true once the search index request has its response" do
    traffic = [ exchange(url: "http://app.test/docs/search_index.json", response: :ok) ]

    expect(helpers.search_index_fetched?(traffic)).to be(true)
  end

  it "is false while the search index response has not arrived" do
    traffic = [ exchange(url: "http://app.test/docs/search_index.json", response: nil) ]

    expect(helpers.search_index_fetched?(traffic)).to be(false)
  end

  it "is false for an exchange whose request Ferrum has not filled in yet" do
    traffic = [ exchange(url: nil, response: :ok) ]

    expect(helpers.search_index_fetched?(traffic)).to be(false)
  end
end

RSpec.describe CdpHelpers, "#with_forced_colors", type: :system do
  def forced_colors? = page.evaluate_script("matchMedia('(forced-colors: active)').matches")

  it "turns high contrast on for the block and off again after it" do
    visit "/rails/view_components/ui/switch_component/off"

    during = with_forced_colors { forced_colors? }

    expect(during).to be(true)
    expect(forced_colors?).to be(false)
  end

  it "turns high contrast off when the block fails" do
    visit "/rails/view_components/ui/switch_component/off"

    expect { with_forced_colors { raise "a failing step" } }.to raise_error("a failing step")
    expect(forced_colors?).to be(false)
  end
end
