module Workspaces
  # The answer to "you blocked them in another community; block them here too?", asked once on the community's home.
  # BlockPrompt holds the rules. See /docs/developer/blocks.
  class BlockPromptsController < ApplicationController
    include WorkspaceScoped

    # Only about someone the viewer is being asked about; anyone else is not found, and nothing is saved.
    def create
      authorize :person, :show?
      person = @workspace.memberships.kept.includes(:user).find(params[:person_id])
      block = params[:answer] == "block"
      BlockPrompt.answer!(user: Current.user, workspace: @workspace, blocked: person.user, block: block)
      name = person.user.full_name
      redirect_to workspace_path(@workspace), notice: block ? t(".blocked", name: name) : t(".kept", name: name)
    rescue ActiveRecord::RecordNotUnique
      redirect_to workspace_path(@workspace)
    end
  end
end
