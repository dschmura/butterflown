module Workspaces
  module Memories
    # The people in a memory: who is mentioned on each part, mentioning someone, and taking a mention off.
    # MentionPolicy decides; Memory::People says what the page shows. See /docs/developer/mentions.
    class MentionsController < ApplicationController
      include WorkspaceScoped

      before_action :set_memory

      def index
        authorize @memory, :show?
        @people = Memory::People.new(@memory, viewer: Current.user, part_id: params[:part])
        @mention = Mention.new(memory_resource: @people.parts.first, mentioned_by: Current.user)
      end

      # Asking the author first, when the person they chose can't see the memory yet.
      def new
        build_mention
        authorize @mention
        redirect_to workspace_memory_mentions_path(@workspace, @memory) unless @people.widens_audience?(@mention)
      end

      def create
        part = build_mention
        authorize @mention

        return ask_for_someone if @mention.mentioned_user.nil? && @mention.typed_name.nil?
        return offer_the_member(@people.member_named(@mention.typed_name)) if @mention.mentioned_user.nil? && @people.member_named(@mention.typed_name)
        return ask_first if @people.widens_audience?(@mention) && params[:confirmed].blank?

        save(part)
      end

      def destroy
        mention = Mention.visible_to(Current.user).joins(:memory_resource).where(memory_resources: { memory_id: @memory.id }).find(params[:id])
        authorize mention
        mention.destroy!
        redirect_to workspace_memory_mentions_path(@workspace, @memory), notice: t(".removed")
      end

      private

      def set_memory
        @memory = Memory.visible_to(Current.user).where(workspace: @workspace).find(params[:memory_id])
      end

      def mention_params = params.require(:mention).permit(:memory_resource_id, :mentioned_user_id, :typed_name)

      # The part chosen, only among the parts of this memory they can see, and the mention it would carry.
      def build_mention
        part = MemoryResource.visible_to(Current.user).where(memory_id: @memory.id).find(mention_params[:memory_resource_id])
        @people = Memory::People.new(@memory, viewer: Current.user, part_id: part.id)
        @mention = part.mentions.new(mentioned_by: Current.user, mentioned_user: chosen_person, typed_name: typed_name)
        part
      end

      def ask_first
        redirect_to new_workspace_memory_mention_path(@workspace, @memory,
          mention: { memory_resource_id: @mention.memory_resource_id, mentioned_user_id: @mention.mentioned_user_id })
      end

      def chosen_person = (User.find_by(id: mention_params[:mentioned_user_id]) if mention_params[:mentioned_user_id].present?)

      def typed_name = mention_params[:typed_name].to_s.squish.presence

      def save(part)
        saved = part.mention(by: Current.user, person: @mention.mentioned_user, name: @mention.typed_name)
        return render_page(saved) unless saved.persisted?

        name = helpers.mentioned_name(saved, community: @workspace)
        redirect_to workspace_memory_mentions_path(@workspace, @memory, part: (part.id unless part.contributor_id == @memory.author_id)),
          notice: saved.pending? ? t("workspaces.memories.mentions.create.asked", name: name) : t("workspaces.memories.mentions.create.named", name: name)
      end

      def ask_for_someone
        @mention.errors.add(:mentioned_user_id, t("workspaces.memories.mentions.create.choose_someone"))
        render_page(@mention)
      end

      # The name typed is a member's: offered as that member instead, so a mention of them asks their consent.
      def offer_the_member(member)
        @mention.errors.add(:typed_name, t("workspaces.memories.mentions.create.is_a_member", name: member.full_name))
        @mention.typed_name = nil
        @mention.mentioned_user = member if @people.choices.include?(member)
        render_page(@mention)
      end

      # The model's refusal of a person is about the choice in the list, so it is shown there.
      def render_page(mention)
        @mention = mention
        if @mention.errors.include?(:mentioned_user)
          @mention.errors.delete(:mentioned_user)
          @mention.errors.add(:mentioned_user_id, t("workspaces.memories.mentions.create.not_mentionable"))
        end
        render :index, status: :unprocessable_content
      end
    end
  end
end
