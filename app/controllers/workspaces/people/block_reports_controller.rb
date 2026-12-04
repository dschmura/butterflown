module Workspaces
  module People
    # Asked after blocking: should the admins know? A yes sends a report with a reason to the moderation queue, under
    # the blocker's name; a no stores nothing. BlockReport holds the rules. See /docs/developer/blocks.
    class BlockReportsController < ApplicationController
      include WorkspaceScoped

      # More than anyone has reason to send; past it, reports wait.
      REPORTS_AN_HOUR = 10

      rate_limit to: REPORTS_AN_HOUR, within: 1.hour, only: :create, name: "block_reports", by: -> { Current.user.id },
        with: -> { redirect_to workspace_person_path(@workspace, params[:person_id]), alert: t("workspaces.people.block_reports.rate_limited") }

      before_action :set_blocked_person
      before_action :once_open, only: %i[new create]

      def new
        @report = report
        authorize @report, :create?
      end

      # "No, don't tell them" sends the same form and stores nothing.
      def create
        @report = report(params.fetch(:block_report, {}).permit(:reason, :note))
        authorize @report
        return redirect_to(workspace_person_path(@workspace, @person), notice: t(".declined")) if params[:decision] == "decline"
        return render(:new, status: :unprocessable_content) unless @report.save

        redirect_to workspace_person_path(@workspace, @person), notice: t(".sent", name: @person.user.full_name)
      rescue ActiveRecord::RecordNotUnique
        already_open
      end

      private

      # A current member the viewer blocks here, or in every community; anyone else is not found.
      def set_blocked_person
        authorize :person, :show?
        @person = @workspace.memberships.kept.includes(:user).find(params[:person_id])
        raise ActiveRecord::RecordNotFound unless Block.where(blocker: Current.user, blocked: @person.user).covering(@workspace).exists?
      end

      # One open report per person, which the database also holds to when two arrive together.
      def once_open
        already_open if BlockReport.open.exists?(workspace: @workspace, reporter: Current.user, reported: @person.user)
      end

      def already_open
        redirect_to workspace_person_path(@workspace, @person), notice: t("workspaces.people.block_reports.already", name: @person.user.full_name)
      end

      def report(attributes = {})
        BlockReport.new(workspace: @workspace, reporter: Current.user, reported: @person.user, **attributes.to_h.symbolize_keys)
      end
    end
  end
end
