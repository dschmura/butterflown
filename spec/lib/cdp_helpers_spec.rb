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
