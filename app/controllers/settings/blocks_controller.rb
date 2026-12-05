module Settings
  # Their own blocks in every community, even ones they've left: widen, narrow or lift each. Nobody is told.
  # See /docs/developer/blocks.
  class BlocksController < ApplicationController
    layout "settings"

    rate_limit to: Workspaces::People::BlocksController::CHANGES_AN_HOUR, within: 1.hour, only: %i[update destroy],
      scope: Workspaces::People::BlocksController::CHANGES_SCOPE, name: "blocks", by: -> { Current.user.id },
      with: -> { redirect_to settings_blocks_path, alert: t("settings.blocks.rate_limited") }

    before_action :set_block, only: %i[update destroy]

    def index
      @blocks = policy_scope(Block).includes(:workspace, :blocked)
        .sort_by { |block| [ helpers.name_or_former_member(block.blocked).downcase, block.workspace.name.downcase, block.id ] }
    end

    def update
      authorize @block
      @block.update!(everywhere: params.dig(:block, :everywhere) == "1")
      redirect_to settings_blocks_path,
        notice: @block.everywhere ? t(".everywhere", name: name) : t(".in_community", name: name, community: @block.workspace.name)
    end

    def destroy
      authorize @block
      @block.destroy!
      redirect_to settings_blocks_path, notice: t(".unblocked", name: name)
    end

    private

    # Only among their own blocks: anyone else's, or one of them, is not found, the same as an id that never was.
    def set_block
      @block = policy_scope(Block).find(params[:id])
    end

    def name = helpers.name_or_former_member(@block.blocked)
  end
end
