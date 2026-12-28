module Workspaces
  # Asking the site admins to allow one longer video, and what they said. See /docs/developer/longer-videos.
  class LongerVideoRequestsController < ApplicationController
    include WorkspaceScoped

    def show
      authorize @workspace, :ask_for_longer_video?
      @request = latest or redirect_to(new_workspace_longer_video_request_path(@workspace))
    end

    def new
      authorize @workspace, :ask_for_longer_video?
      return redirect_to(workspace_longer_video_request_path(@workspace)) if open_already?

      @request = asking(seconds: params[:seconds].presence, bytes: params[:bytes])
      redirect_to workspace_path(@workspace), alert: t(".not_a_video") unless @request.valid?
    end

    def create
      authorize @workspace, :ask_for_longer_video?
      return redirect_to(workspace_longer_video_request_path(@workspace)) if open_already?

      @request = asking(**request_params)
      if @request.save
        redirect_to workspace_longer_video_request_path(@workspace), notice: t(".asked")
      else
        render :new, status: :unprocessable_content
      end
    rescue ActiveRecord::RecordNotUnique
      redirect_to workspace_longer_video_request_path(@workspace)
    end

    private

    def asking(**facts) = LongerVideoRequest.new(**facts, workspace: @workspace, user: Current.user)

    def mine = LongerVideoRequest.where(workspace: @workspace, user: Current.user)

    def latest = mine.order(:created_at).last

    def open_already? = mine.waiting.exists? || LongerVideoRequest.usable_by(Current.user, @workspace)

    def request_params = params.expect(longer_video_request: %i[seconds bytes note]).to_h.symbolize_keys
  end
end
