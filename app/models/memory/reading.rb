class Memory
  # One memory as one viewer reads it: its own resources, its reflections with their comments, and its comments,
  # all through what that viewer may see. See /docs/developer/screens.
  class Reading
    Reflection = Data.define(:resource, :photos, :files, :comments)

    attr_reader :memory

    def initialize(memory, viewer:)
      @memory = memory
      @viewer = viewer
    end

    def author_parts = resources.reject(&:perspective?)

    # Its title, when and where, for a viewer who may have them.
    def description
      return @description if defined?(@description)

      @description = Memory.describe_for(@viewer, [ memory ])[memory.id]
    end

    def reflections
      resources.select(&:reflection?).map do |resource|
        photos, files = %i[kind_photo? kind_file?].map { |kind| resources.select { |part| part.public_send(kind) && part.contributor_id == resource.contributor_id } }
        Reflection.new(resource: resource, photos: photos, files: files, comments: comments_on(resource))
      end
    end

    def comments = comments_on(memory)

    # The memory this one follows, when the viewer sees both; credited like any other.
    def follows
      return @follows if defined?(@follows)

      @follows = memory.follows_for(@viewer)
    end

    # For the memory's own author: each following memory's link, by that memory's id, to take off.
    def links_the_author_may_remove
      return {} unless memory.author_id == @viewer&.id

      MemoryLink.active.where(upstream_id: memory.id).pluck(:downstream_id, :id).to_h
    end

    # The memories that follow this one and the viewer sees, as feed cards, read together.
    def related
      @related ||= Feed.new(memory.related_for(@viewer).includes(:author, workspace: :memberships).to_a, viewer: @viewer).entries
    end

    # The open removal requests on what the page shows, read once; each still decides whom it is shown to.
    def open_requests_on(resource)
      @open_requests ||= RemovalRequest.open.where(memory_resource_id: resources.map(&:id)).to_a.group_by(&:memory_resource_id)
      @open_requests.fetch(resource.id, [])
    end

    # People and typed names shown on a resource, as credits: approved, and readable with their name under any block.
    def named_on(resource)
      named_mentions.fetch(resource.id, []).map { |mention| credit_of(mention) }
    end

    # Everyone named on the author's own parts, once each, after the author if they were there; no one when nobody is named.
    # A part behind its own content warning keeps its names there.
    def who_was_there
      named = author_parts.reject { |part| part.content_warning.present? }.flat_map { |part| named_mentions.fetch(part.id, []) }
      return [] if named.empty?

      once = named.uniq { |mention| mention.mentioned_user_id || mention.typed_name.downcase }
      others = once.reject { |mention| mention.mentioned_user_id == memory.author_id }.map { |mention| credit_of(mention) }
      memory.author_was_there ? [ memory.credit, *others ] : others
    end

    # The tags on the memory, one of its reflections, photos or files, by name, read once for the page.
    def tags_on(record)
      @tags_on ||= Tagging.visible_to(@viewer).where(taggable: [ memory, *resources.select { |part| part.reflection? || part.kind_photo? || part.kind_file? } ])
        .includes(:tag).to_a
        .group_by { |tagging| [ tagging.taggable_type, tagging.taggable_id ] }
      @tags_on.fetch([ record.class.name, record.id ], []).map(&:tag).sort_by(&:normalized_name)
    end

    # The parts and comments on the page with a file still being prepared, which the page listens to until it is ready.
    def preparing_files
      written = resources.reject(&:kind_photo?) + all_comments
      waiting = StoredFile.where(holder: written, state: "processing").distinct.pluck(:holder_type, :holder_id).to_set
      written.select { |record| waiting.include?([ record.class.polymorphic_name, record.id ]) }
    end

    # Folded behind one line for a viewer who blocked its writer, never when credited anonymously, where the fold
    # would say who wrote it. A writer's block against the viewer already hides it through visible_to.
    def folded?(record)
      return false if record.credit.anonymous?

      blocked_by_viewer.include?(record.respond_to?(:contributor_id) ? record.contributor_id : record.author_id)
    end

    private

    def credit_of(mention)
      return Credit.new(name: mention.typed_name, former_member: false) if mention.mentioned_user_id.nil?
      return memory.credit if mention.mentioned_user_id == memory.author_id

      Credit.of(mention.mentioned_user, community: memory.workspace)
    end

    def blocked_by_viewer
      @blocked_by_viewer ||= Block.where(blocker_id: @viewer.id)
        .merge(Block.where(workspace_id: memory.workspace_id).or(Block.where(everywhere: true))).pluck(:blocked_id).to_set
    end

    def resources
      @resources ||= MemoryResource.visible_to(@viewer).where(memory_id: memory.id).includes(:memory).order(:id).to_a.tap do |found|
        found.each { |resource| resource.seen_by!(@viewer) && resource.memory.seen_by!(@viewer) }
        preload(found.select(&:kind_photo?), Photo::ON_A_MEMORY)
        preload(found.reject(&:kind_photo?), :rich_text_words)
        preload(found.select(&:reflection?), [ :contributor, { memory: { workspace: :memberships } } ])
      end
    end

    def comments_on(commentable)
      all_comments.select { |comment| comment.commentable_type == commentable.class.name && comment.commentable_id == commentable.id }
    end

    # Each knows what it is on, from the memory and the reflections already read, without asking again.
    def all_comments
      @all_comments ||= Comment.visible_to(@viewer).where(memory_id: memory.id).with_rich_text_words.includes(:author, memory: { workspace: :memberships }).order(:created_at, :id).to_a.tap do |found|
        found.each { |comment| comment.seen_by!(@viewer) }
        ActiveRecord::Associations::Preloader.new(records: found, associations: :commentable, available_records: [ memory, *resources ]).call if found.any?
      end
    end

    def named_mentions
      @named_mentions ||= Mention.visible_to(@viewer).approved.where(memory_resource_id: resources.map(&:id)).order(:id)
        .includes(memory_resource: :memory).to_a.select(&:name_shown?).tap { |found| preload(found.reject { |mention| [ nil, memory.author_id ].include?(mention.mentioned_user_id) }, :mentioned_user) }
        .group_by(&:memory_resource_id)
    end

    def preload(records, associations)
      ActiveRecord::Associations::Preloader.new(records: records, associations: associations).call if records.any?
    end
  end
end
