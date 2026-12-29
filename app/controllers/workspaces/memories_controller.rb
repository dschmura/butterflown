module Workspaces
  # A community's feed, the page of one memory, and its author's form to post, change or delete it.
  # Every read goes through Memory.visible_to. See /docs/developer/screens.
  class MemoriesController < ApplicationController
    include WorkspaceScoped

    before_action :set_memory, only: %i[show edit update destroy]

    def index
      authorize :memory, :index?
      @filter_tags = tags_asked_for
      feed = Memory.browse_for(Current.user, tags: @filter_tags).hiding_authors_blocked_by(Current.user).where(workspace: @workspace)
        .includes(:author, workspace: :memberships).order(created_at: :desc, id: :desc)
      @pagy, page = pagy(feed, limit: 20)
      @feed = Memory::Feed.new(page, viewer: Current.user)
      @may_share = policy(@workspace.draft_memory(by: Current.user)).create?
      @block_prompts = policy(:person).index? ? BlockPrompt.due_for(Current.user, @workspace).to_a : []
      @blocked_in = BlockPrompt.blocked_in(Current.user, @block_prompts.map(&:user), except: @workspace) if @block_prompts.any?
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
      return if refuse_while_held

      @memory.load_own_parts
    end

    def update
      authorize @memory
      authorize @memory, :add_parts? if adding_parts?
      return if refuse_while_held

      if @memory.update(**memory_attributes, own_resources_attributes: resource_params)
        redirect_to workspace_memory_path(@workspace, @memory), notice: t(".saved")
      else
        @memory.load_own_parts
        render :edit, status: :unprocessable_content
      end
    end

    def destroy
      authorize @memory
      @memory.discard!
      redirect_to workspace_path(@workspace), notice: t(".deleted")
    end

    private

    # Only words the viewer knows here. One they don't, or too many at once, is not found, the same as one that
    # never was, so a filter never says a word exists or what it is.
    def tags_asked_for
      ids = [ *params[:tag] ].grep(String).compact_blank.uniq
      return [] if ids.empty?

      found = (Tag.known_to(Current.user, community: @workspace).where(id: ids).to_a if ids.size <= Tagging::PER_ITEM)
      raise ActiveRecord::RecordNotFound unless found&.size == ids.size

      found.sort_by(&:normalized_name)
    end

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
      permitted = memory_params.permit(:title, :place, :visibility, :visible_to_guests, :anonymous, :content_warning, :comment_rule, :reflect_rule,
        :follows_memory_id, :author_was_there, :who_others, who_ids: [], person_ids: [], moment_attributes: %i[precision day month season year around])
      permitted.delete(:anonymous) unless @workspace.anonymous_posting?
      permitted = permitted.except(:author_was_there, :who_ids, :who_others) unless policy(@memory || @workspace.draft_memory(by: Current.user)).name_people?
      permitted.to_h.symbolize_keys
    end

    # "Keep as a draft" keeps a new memory to its author, whatever audience the form had picked.
    # The people picked go too, so none of them (a blocked one, say) can refuse the draft.
    def as_draft = params[:draft].present? ? { visibility: "only_me", person_ids: [] } : {}

    # A part's kind is chosen once, when it is added; an existing part keeps its own.
    def resource_params
      MemoryResource.captions_only((memory_params.permit(own_resources_attributes: %i[id kind body words photo alt_text taken_on place share_details cover position _destroy])[:own_resources_attributes] || {}).to_h)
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
