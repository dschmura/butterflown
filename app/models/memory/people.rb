class Memory
  # The people in a memory, for its People page: the parts a viewer may mention people on, what each shows that
  # viewer, and who they may mention. Every read goes through visible_to. See /docs/developer/mentions.
  class People
    attr_reader :memory, :viewer

    def initialize(memory, viewer:, part_id: nil)
      @memory = memory
      @viewer = viewer
      @part_id = part_id
    end

    # The author's own parts, and the one reflection the page was opened from.
    def parts
      @parts ||= begin
        reachable = MemoryResource.visible_to(viewer).where(memory_id: memory.id).order(:id)
        own = reachable.where(contributor_id: memory.author_id).to_a
        reflection = (reachable.where.not(contributor_id: memory.author_id).find_by(id: @part_id) if @part_id.present?)
        [ *own, reflection ].compact
      end
    end

    # A mention as this viewer may see it: named for everyone once its name shows; otherwise only to the person
    # mentioned, whoever added it, and the author, who may take any mention off. Nil when it isn't theirs to see.
    def seen_as(mention)
      return :named if mention.name_shown?
      return :you if mention.mentioned_user_id == viewer.id
      return :added_by_you if mention.mentioned_by_id == viewer.id

      :not_shown if memory.author_id == viewer.id
    end

    def listed_on(part)
      mentions.fetch(part.id, []).filter_map { |mention| (seen = seen_as(mention)) && [ mention, seen ] }
    end

    # Themselves first, then the community's members, less anyone they blocked. The author may mention anyone of
    # them; anyone else only those who can already see the memory, since only the author widens its audience.
    def choices
      @choices ||= begin
        everyone = [ viewer, *memory.workspace.people_to_name(by: viewer).sort_by(&:full_name) ]
        authored? ? everyone : everyone.select { |person| sees?(person) }
      end
    end

    # The author mentioning someone who can't see a shared memory yet lets them see it, so they are asked first.
    def widens_audience?(mention)
      authored? && mention.mentioned_user.present? && memory.visibility != "only_me" && !sees?(mention.mentioned_user)
    end

    # A typed name is for someone who isn't a member: the member whose name it is, when there is one.
    def member_named(typed)
      wanted = normalized(typed)
      memory.workspace.memberships.kept.includes(:user).map(&:user).find { |person| normalized(person.full_name) == wanted }
    end

    # Whether a mention of them waits for their answer: anyone but the viewer, unless they're okay appearing.
    def asks_first?(person)
      return false if person.nil? || person == viewer

      memory.workspace.memberships.kept.find_by(user: person)&.mention_setting != "okay"
    end

    def authored? = memory.author_id == viewer.id

    private

    def mentions
      @mentions ||= Mention.visible_to(viewer).where(memory_resource_id: parts.map(&:id)).includes(:mentioned_user, memory_resource: :memory)
        .order(:id).group_by(&:memory_resource_id)
    end

    # Whether they could see it, counting a memory they hid for themselves, which must not tell that they hid it.
    def sees?(person) = Memory.visible_to(person, counting_hidden_for_me: true).exists?(memory.id)

    def normalized(name) = name.to_s.unicode_normalize(:nfkc).squish.downcase
  end
end
