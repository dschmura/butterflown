module Exits
  # Deleting one of your own memories from your exit page. See /docs/developer/leaving.
  class MemoriesController < ApplicationController
    include ExitPageScoped

    limits_deletions only: :destroy
    before_action :require_deleting_allowed

    def destroy
      memory = @exit_page.memory(params[:id])
      authorize memory
      memory.discard!
      redirect_to exit_path(@exit_page.workspace), notice: t(".deleted"), status: :see_other
    end
  end
end
