# frozen_string_literal: true

require "rails_helper"

RSpec.describe ApplicationHelper, "#sidebar_collapsed?" do
  def with_cookie(value)
    helper.request.cookies[:sidebar_collapsed] = value
  end

  it "is true when the cookie is \"true\"" do
    with_cookie("true")

    expect(helper.sidebar_collapsed?).to be(true)
  end

  it "is false when the cookie is \"false\"" do
    with_cookie("false")

    expect(helper.sidebar_collapsed?).to be(false)
  end

  it "is false when there is no cookie" do
    expect(helper.sidebar_collapsed?).to be(false)
  end
end
