module Workspaces
  # Asking the author or the admins for something to be removed, and the page of one request. RemovalRequest holds
  # the rules; RemovalRequestPolicy decides who may. See /docs/developer/moderation.
  class RemovalRequestsController < ApplicationController
    include WorkspaceScoped

    def new
      @parts = parts_offered
      @removal_request = RemovalRequest.new(memory_resource: @parts.first, requester: Current.user)
      authorize @removal_request
    end

    def create
      @removal_request = RemovalRequest.new(memory_resource: chosen_resource, requester: Current.user, **request_attributes)
      authorize @removal_request
      if @removal_request.save
        redirect_to workspace_removal_request_path(@workspace, @removal_request), notice: t(".sent")
      else
        @parts = [ @removal_request.memory_resource ]
        render :new, status: :unprocessable_content
      end
    end

    def show
      @removal_request = RemovalRequest.where(workspace: @workspace).find(params[:id])
      authorize @removal_request
      @part_shown = part_shown?(@removal_request)
    end

    private

    # From a memory, the author's parts the person sees, to choose among; from a reflection, that one.
    def parts_offered
      seen = MemoryResource.visible_to(Current.user).where(memory_id: Memory.visible_to(Current.user).where(workspace: @workspace).select(:id))
      return [ seen.find(params[:memory_resource_id]) ] if params[:memory_resource_id].present?

      memory = Memory.visible_to(Current.user).where(workspace: @workspace).find(params[:memory_id])
      seen.where(memory: memory, contributor_id: memory.author_id).includes(:memory, :contributor, :rich_text_words).order(:id).to_a.presence || raise(ActiveRecord::RecordNotFound)
    end

    # What they hid for themselves still counts as theirs to ask about. Anything else they can't see is nil, and
    # the policy refuses it like one they can't see, so ids can't be probed.
    def chosen_resource
      here = Memory.visible_to(Current.user, counting_hidden_for_me: true).where(workspace: @workspace)
      MemoryResource.visible_to(Current.user, counting_hidden_for_me: true).where(memory_id: here.select(:id))
        .find_by(id: params.dig(:removal_request, :memory_resource_id))
    end

    # The author always sees what it is about; the person who asked, only while it is still theirs to see.
    def part_shown?(request)
      return false if request.memory_resource.nil?
      return true unless request.requester_id == Current.user.id

      MemoryResource.visible_to(Current.user, counting_hidden_for_me: true).exists?(request.memory_resource_id)
    end

    # The route, the reason and the requester's own hide; never who asked, who answers, the outcome or the clock.
    def request_attributes
      permitted = params.require(:removal_request).permit(:recipients, :reason, :hide_from_me)
      permitted[:recipients] = "author" unless RemovalRequest::RECIPIENTS.include?(permitted[:recipients])
      permitted.to_h.symbolize_keys
    end
  end
end
