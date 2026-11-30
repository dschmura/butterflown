module Workspaces
  # A community's feed, the page of one memory, and its author's form to post, change or delete it.
  # Every read goes through Memory.visible_to. See /docs/developer/screens.
  class MemoriesController < ApplicationController
    include WorkspaceScoped

    before_action :set_memory, only: %i[show edit update destroy]

    def index
      authorize :memory, :index?
      feed = Memory.visible_to(Current.user).hiding_authors_blocked_by(Current.user).where(workspace: @workspace)
        .includes(:author, workspace: :memberships).order(created_at: :desc, id: :desc)
      @pagy, page = pagy(feed, limit: 20)
      @feed = Memory::Feed.new(page, viewer: Current.user)
      @may_share = policy(@workspace.draft_memory(by: Current.user)).create?
    end

    def show
      authorize @memory
      @reading = Memory::Reading.new(@memory, viewer: Current.user)
    end

    def new
      @memory = @workspace.draft_memory(by: Current.user)
      authorize @memory
      # Started from a memory's "Write a memory that follows from this"; the picker shows it only if they can see it.
      @memory.follows_memory_id = params[:follows] if params[:follows].present?
    end

    def create
      authorize @workspace.draft_memory(by: Current.user)
      @memory = @workspace.post_memory(author: Current.user, resources: new_resources, **memory_attributes, **as_draft)
      if @memory.persisted?
        redirect_to workspace_memory_path(@workspace, @memory), notice: @memory.visibility == "only_me" ? t(".saved_private") : t(".saved")
      else
        render :new, status: :unprocessable_content
      end
    end

    def edit
      authorize @memory
      refuse_while_held
    end

    def update
      authorize @memory
      authorize @memory, :add_parts? if adding_parts?
      return if refuse_while_held

      if @memory.update(**memory_attributes, own_resources_attributes: resource_params)
        redirect_to workspace_memory_path(@workspace, @memory), notice: t(".saved")
      else
        render :edit, status: :unprocessable_content
      end
    end

    def destroy
      authorize @memory
      @memory.discard!
      redirect_to workspace_path(@workspace), notice: t(".deleted")
    end

    private

    def set_memory
      found = Memory.visible_to(Current.user).where(workspace: @workspace)
      # The page credits everyone through the community's memberships; the form credits no one.
      found = found.includes(:author, workspace: :memberships) if action_name == "show"
      @memory = found.find(params[:id]).seen_by!(Current.user)
    end

    def memory_params
      params.require(:memory)
    end

    # Never the author, the community, or anything moderation or deletion sets; anonymous only where allowed.
    def memory_attributes
      permitted = memory_params.permit(:visibility, :visible_to_guests, :anonymous, :content_warning, :comment_rule, :reflect_rule, :follows_memory_id, person_ids: [])
      permitted.delete(:anonymous) unless @workspace.anonymous_posting?
      permitted.to_h.symbolize_keys
    end

    # "Save as draft" keeps a new memory to its author, whatever audience the form had picked.
    # The people picked go too, so none of them (a blocked one, say) can refuse the draft.
    def as_draft = params[:draft].present? ? { visibility: "only_me", person_ids: [] } : {}

    # A part's kind is chosen once, when it is added; an existing part keeps its own.
    def resource_params
      MemoryResource.captions_only((memory_params.permit(own_resources_attributes: %i[id kind body words photo alt_text taken_on place share_details _destroy])[:own_resources_attributes] || {}).to_h)
        .transform_values { |attrs| attrs["id"].present? ? attrs.except("kind") : attrs }
    end

    def adding_parts? = resource_params.values.any? { |attrs| attrs["id"].blank? && !Memory::Composing::UNTOUCHED.call(attrs) }

    # Moderation holds it: the author can't change it now, though they may still delete it.
    def refuse_while_held
      return false unless @memory.held_by_moderation?

      redirect_to workspace_memory_path(@workspace, @memory), alert: t("workspaces.memories.held")
      true
    end

    # A new memory's parts: the slots the author filled in, without ids or deletions.
    def new_resources
      resource_params.values.map { |attrs| attrs.except("id", "_destroy") }
        .reject { |attrs| Memory::Composing::UNTOUCHED.call(attrs) }.map(&:symbolize_keys)
    end
  end
end
