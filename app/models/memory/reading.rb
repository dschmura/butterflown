class Memory
  # One memory as one viewer reads it: its own resources, its reflections with their comments, and its comments,
  # all through what that viewer may see. See /docs/developer/screens.
  class Reading
    Reflection = Data.define(:resource, :comments)

    attr_reader :memory

    def initialize(memory, viewer:)
      @memory = memory
      @viewer = viewer
    end

    def own_resources = resources.reject(&:perspective?)

    def reflections
      resources.select(&:reflection?).map { |resource| Reflection.new(resource: resource, comments: comments_on(resource)) }
    end

    def comments = comments_on(memory)

    # People and typed names shown on a resource, as credits: approved, and readable with their name under any block.
    def named_on(resource)
      named_mentions.fetch(resource.id, []).select(&:name_shown?).map do |mention|
        next Credit.new(name: mention.typed_name, former_member: false) if mention.mentioned_user.nil?

        Credit.of(mention.mentioned_user, community: memory.workspace)
      end
    end

    # Folded behind one line for a viewer who blocked its writer, never when credited anonymously, where the fold
    # would say who wrote it. A writer's block against the viewer already hides it through visible_to.
    def folded?(record)
      return false if record.credit.anonymous?

      blocked_by_viewer.include?(record.respond_to?(:contributor_id) ? record.contributor_id : record.author_id)
    end

    private

    def blocked_by_viewer
      @blocked_by_viewer ||= Block.where(blocker_id: @viewer.id)
        .merge(Block.where(workspace_id: memory.workspace_id).or(Block.where(everywhere: true))).pluck(:blocked_id).to_set
    end

    def resources
      @resources ||= MemoryResource.visible_to(@viewer).where(memory_id: memory.id).includes(:memory).order(:id).to_a.tap do |found|
        preload(found.select(&:kind_photo?), photo_attachment: :blob)
        preload(found.select(&:reflection?), [ :contributor, { memory: { workspace: :memberships } } ])
      end
    end

    def comments_on(commentable)
      all_comments.select { |comment| comment.commentable_type == commentable.class.name && comment.commentable_id == commentable.id }
    end

    def all_comments
      @all_comments ||= Comment.visible_to(@viewer).where(memory_id: memory.id).includes(:author, memory: { workspace: :memberships }).order(:created_at, :id).to_a
    end

    def named_mentions
      @named_mentions ||= Mention.visible_to(@viewer).approved.where(memory_resource_id: resources.map(&:id)).order(:id)
        .includes(memory_resource: :memory).to_a.tap { |found| preload(found.select(&:mentioned_user_id), :mentioned_user) }
        .group_by(&:memory_resource_id)
    end

    def preload(records, associations)
      ActiveRecord::Associations::Preloader.new(records: records, associations: associations).call if records.any?
    end
  end
end
