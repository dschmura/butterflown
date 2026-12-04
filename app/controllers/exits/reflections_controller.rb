module Exits
  # Deleting one of your own reflections, with the photos you added beside it, from your exit page.
  # See /docs/developer/leaving.
  class ReflectionsController < ApplicationController
    include ExitPageScoped

    limits_deletions only: :destroy
    before_action :require_deleting_allowed

    def destroy
      reflection = @exit_page.reflection(params[:id])
      authorize reflection, :delete_from_exit_page?, policy_class: ReflectionPolicy
      Memory::Reflecting.new(memory: reflection.memory, writer: Current.user).destroy!
      redirect_to exit_path(@exit_page.workspace), notice: t(".deleted"), status: :see_other
    end
  end
end
