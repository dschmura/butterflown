class Memory
  # The people its author names from the memory's form: members, and typed names for anyone else. Each is an
  # ordinary mention of the author's, on their own words. See /docs/developer/mentions.
  module WhoWasThere
    extend ActiveSupport::Concern

    # New names one save can add, as many as the People page allows in a few minutes.
    NAMES_AT_A_TIME = 30

    included do
      validate :who_was_there_can_be_named, if: :naming_who?
      before_save :hold_names_on_parts_going, if: :naming_who?
      after_save :name_who_was_there, if: :naming_who?
    end

    # The members they may name. The author answers for themselves with "I was there" (author_was_there).
    def who_offered = @who_offered ||= people_here.choices - [ author ]

    def who_ids = @who_ids&.without(author_id) || (authors_mentions.filter_map(&:mentioned_user_id) & who_offered.map(&:id))

    def who_ids=(ids)
      @who_ids = Array(ids).compact_blank.map(&:to_i).uniq
    end

    # Names of people who aren't members, as one line to type in, with commas between.
    def who_others = @who_others || editable_names.map(&:typed_name).join(", ")

    def who_others=(text)
      @who_others = text.to_s
    end

    private

    # An anonymous memory names nobody: a name could say who wrote it.
    def naming_who? = (!@who_ids.nil? || !@who_others.nil?) && !anonymous?

    def people_here = @people_here ||= People.new(self, viewer: author)

    def authors_mentions
      return [] if new_record?

      @authors_mentions ||= Mention.joins(:memory_resource).where(memory_resources: { memory_id: id }, mentioned_by_id: author_id).order(:id).to_a
    end

    # One with a comma in it, typed on the People page, would come apart here, so it is left to that page.
    def editable_names = authors_mentions.select { |mention| mention.typed_name.present? && mention.typed_name.exclude?(",") }

    def other_names = who_others.split(",").map(&:squish).compact_blank.uniq { |name| plain(name) }

    def plain(name) = name.unicode_normalize(:nfkc).squish.downcase

    def who_was_there_can_be_named
      errors.add(:who_ids, :not_mentionable) if (who_ids - who_offered.map(&:id)).any?
      errors.add(:who_others, :too_long, count: Mention::TYPED_NAME_LIMIT) if other_names.any? { |name| name.length > Mention::TYPED_NAME_LIMIT }
      errors.add(:who_others, :too_many, count: NAMES_AT_A_TIME) if new_people.size + new_names.size > NAMES_AT_A_TIME

      # Named as a member instead, so the mention asks their consent.
      member = new_names.filter_map { |name| people_here.member_named(name) }.first if other_names.size <= NAMES_AT_A_TIME
      errors.add(:who_others, refusal_of(member), name: member.full_name) if member
    end

    def refusal_of(member)
      return :is_the_author if member == author

      who_offered.include?(member) ? :is_a_member : :not_mentionable
    end

    def new_people = who_ids - authors_mentions.map(&:mentioned_user_id)

    def new_names
      typed = authors_mentions.filter_map(&:typed_name).map { |name| plain(name) }
      other_names.reject { |name| typed.include?(plain(name)) }
    end

    # Taking a photo off takes its mentions with it, yet the people were there all the same. A replaced one hands them on.
    def hold_names_on_parts_going
      @author_unticked = author_was_there_changed?(to: false)
      going = own_parts.select(&:marked_for_destruction?).map(&:id) - own_parts.map { |own| own.replaces_id.to_i }
      leaving, staying = authors_mentions.partition { |mention| going.include?(mention.memory_resource_id) }
      @names_held = leaving.select { |mention| still_named?(mention) && staying.none? { |other| same_person?(other, mention) } }
        .uniq { |mention| mention.mentioned_user_id || plain(mention.typed_name) }
    end

    def name_who_was_there
      part = own_parts.reject { |own| own.marked_for_destruction? || own.destroyed? }.min_by { |own| own.kind_written_reflection? ? 0 : 1 }
      return if part.nil?

      people, names = new_people, new_names
      authors_mentions.each { |mention| mention.destroy! unless still_named?(mention) }
      @names_held.each { |mention| put_back(mention, part) }
      User.where(id: people).each { |person| name_person(person, part) }
      names.each { |name| part.mention(by: author, name: name) }
      @who_ids = @who_others = @authors_mentions = nil
    end

    # Someone the form can't offer, gone or blocked since, isn't the form's to take off.
    def still_named?(mention)
      return !@author_unticked if mention.mentioned_user_id == author_id
      return other_names.any? { |name| plain(name) == plain(mention.typed_name) } || editable_names.exclude?(mention) if mention.typed_name.present?

      who_ids.include?(mention.mentioned_user_id) || who_offered.map(&:id).exclude?(mention.mentioned_user_id)
    end

    def same_person?(one, other)
      return one.mentioned_user_id == other.mentioned_user_id if other.mentioned_user_id

      one.typed_name.present? && plain(one.typed_name) == plain(other.typed_name)
    end

    # With the answer already given, so nobody is asked twice.
    def put_back(mention, part)
      part.mentions.create(mention.slice(:mentioned_user, :typed_name, :mentioned_by, :state, :state_changed_at, :expires_at))
    end

    # Mentioned on that part by someone else already, the mention becomes the author's, answer and all.
    def name_person(person, part)
      return if part.mention(by: author, person: person).persisted?

      part.mentions.find_by(mentioned_user: person)&.update!(mentioned_by: author)
    end
  end
end
