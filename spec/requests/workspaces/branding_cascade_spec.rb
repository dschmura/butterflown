require "rails_helper"

RSpec.describe "Workspace branding cascade", type: :request do
  describe "on workspace-scoped routes" do
    def sign_in_owner_of_workspace(**attributes)
      workspace = create(:workspace, **attributes)
      sign_in_as_owner_of(workspace)
      workspace
    end

    it "emits data-workspace-branded on <main>" do
      workspace = sign_in_owner_of_workspace(primary_color: 270)
      get workspace_path(workspace)
      expect(response.body).to match(/<main[^>]+data-workspace-branded/)
    end

    it "emits the hue's AAA shades, light and dark, as OKLCH literals" do
      workspace = sign_in_owner_of_workspace(primary_color: 270)
      get workspace_path(workspace)
      accent = Workspace::Accent.for(270)
      expect(response.body).to include("--ws-primary-light: oklch(#{accent.light.join(" ")})")
      expect(response.body).to include("--ws-primary-dark: oklch(#{accent.dark.join(" ")})")
    end

    it "emits no workspace override when primary_color is nil, so the brand shows through" do
      workspace = sign_in_owner_of_workspace(primary_color: 270)
      workspace.update!(primary_color: nil)
      get workspace_path(workspace)
      expect(response.body).not_to include("--ws-primary")
      expect(response.body).not_to include("data-workspace-branded")
    end

    it "emits no workspace override at the stored default 210, which is indistinguishable from unset" do
      workspace = sign_in_owner_of_workspace(primary_color: Identity::DEFAULT_HUE)
      get workspace_path(workspace)
      expect(response.body).not_to include("--ws-primary")
      expect(response.body).not_to include("data-workspace-branded")
    end
  end

  describe "on non-workspace routes" do
    it "does not emit data-workspace-branded on the home page" do
      get new_session_path
      expect(response.body).not_to include("data-workspace-branded")
    end

    it "does not emit data-workspace-branded on the home page when signed in" do
      sign_in(create(:user))
      get new_session_path
      expect(response.body).not_to include("data-workspace-branded")
    end
  end
end
