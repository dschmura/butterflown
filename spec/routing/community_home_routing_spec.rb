require "rails_helper"

RSpec.describe "A community's home", type: :routing do
  it "is its memories feed" do
    expect(get: "/workspaces/lakeside-school").to route_to("workspaces/memories#index", slug: "lakeside-school")
  end

  it "keeps the template's Overview by address, and new and edit where they were" do
    expect(get: "/workspaces/lakeside-school/overview").to route_to("workspaces#show", slug: "lakeside-school")
    expect(get: "/workspaces/new").to route_to("workspaces#new")
    expect(get: "/workspaces/lakeside-school/edit").to route_to("workspaces#edit", slug: "lakeside-school")
    expect(patch: "/workspaces/lakeside-school").to route_to("workspaces#update", slug: "lakeside-school")
  end
end
