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
      answered(person, block)
    rescue ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid
      answered(person, block)
    end

    private

    # The same answer when a second press of the button lands with the first.
    def answered(person, block)
      name = person.user.full_name
      redirect_to workspace_path(@workspace),
        notice: block ? t("workspaces.block_prompts.create.blocked", name: name) : t("workspaces.block_prompts.create.kept", name: name)
    end
  end
end
