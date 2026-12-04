module Workspaces
  module People
    # Blocking someone from their page, and lifting it there. One step, no reason asked, and the person blocked is
    # never told. Block holds the rules; BlockPolicy decides who may. See /docs/developer/blocks.
    class BlocksController < ApplicationController
      include WorkspaceScoped

      # Plenty for anyone changing their mind; past it, blocking and unblocking wait. Settings counts against it too.
      CHANGES_AN_HOUR = 20
      CHANGES_SCOPE = "blocks".freeze

      rate_limit to: CHANGES_AN_HOUR, within: 1.hour, only: %i[create destroy], scope: CHANGES_SCOPE, name: "blocks",
        by: -> { Current.user.id },
        with: -> { redirect_to workspace_person_path(@workspace, params[:person_id]), alert: t("workspaces.people.blocks.rate_limited") }

      before_action :set_person

      def new
        return redirect_to(workspace_person_path(@workspace, @person)) if blocking?

        @block = Block.new(workspace: @workspace, blocker: Current.user, blocked: @person.user)
        authorize @block, :create?
      end

      def create
        return redirect_to(workspace_person_path(@workspace, @person)) if blocking?

        @block = Block.new(workspace: @workspace, blocker: Current.user, blocked: @person.user, everywhere: everywhere?)
        authorize @block
        return redirect_to(workspace_person_path(@workspace, @person)) unless @block.save

        redirect_to new_workspace_person_block_report_path(@workspace, @person)
      rescue ActiveRecord::RecordNotUnique
        redirect_to workspace_person_path(@workspace, @person)
      end

      # Every block of theirs that holds here: one made here, or one made for every community.
      def destroy
        blocks = policy_scope(Block).where(blocked: @person.user).covering(@workspace)
        blocks.each { |block| authorize block }.each(&:destroy!)
        redirect_to workspace_person_path(@workspace, @person), notice: t(".unblocked", name: @person.user.full_name)
      end

      private

      # A current member other than the viewer; anyone else is not found, the same as an id that never was.
      def set_person
        authorize :person, :show?
        @person = @workspace.memberships.kept.includes(:user).find(params[:person_id])
        raise ActiveRecord::RecordNotFound if @person.user_id == Current.user.id
      end

      def blocking? = Block.where(blocker: Current.user, blocked: @person.user).covering(@workspace).exists?

      def everywhere? = params.dig(:block, :everywhere) == "1"
    end
  end
end
