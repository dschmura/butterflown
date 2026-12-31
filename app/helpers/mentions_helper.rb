module MentionsHelper
  QUIET_LINK = "inline-flex min-h-input min-w-11 items-center rounded px-2 text-sm font-medium text-interactive hover:text-interactive-hover focus-ring".freeze

  TAG_PILL = "inline-flex min-h-input items-center rounded-full border px-3 text-sm focus-ring " \
             "hover:border-interactive hover:text-text-heading".freeze

  # A link set in the text; flush lines its words up with the text above, past its own padding.
  def quiet_link_classes(flush: false, class: nil) = token_list(("-ms-2" if flush), QUIET_LINK, binding.local_variable_get(:class))

  # A tag as a link, in a line of them; a full target height for touch (WCAG 2.5.5).
  def tag_pill_classes(chosen: false)
    "#{TAG_PILL} #{chosen ? "border-interactive bg-interactive-subtle text-text-heading" : "border-border-strong bg-surface-raised text-text-muted"}"
  end

  NOTICE_CARD = "rounded-lg border border-border px-5 py-4".freeze

  # A quiet bordered note above a page's content: a filter in force, a block, a question to answer. `class:` replaces
  # the space above it.
  def notice_card_classes(class: nil) = token_list(binding.local_variable_get(:class) || "mt-8", NOTICE_CARD)

  # The part someone is mentioned on, in a line: a photo or a file by its description, words by their opening.
  # Nothing of what they hid for themselves.
  def mentioned_part(resource, hidden:)
    return t("mentions.part.hidden") if hidden
    return t("mentions.part.photo", alt: photo_alt(resource)) if resource.kind_photo?
    return file_name(resource) if resource.kind_file?

    excerpt = words_excerpt(resource, length: 120)
    resource.reflection? ? t("mentions.part.reflection", credit: credit_label(resource.credit), words: excerpt) : excerpt
  end

  # Which part of a memory, as the People page names it.
  def part_heading(resource)
    return t("workspaces.memories.mentions.part.photo", alt: photo_name(resource)) if resource.kind_photo?
    return file_name(resource) if resource.kind_file?
    return t("workspaces.memories.mentions.part.reflection", credit: credit_label(resource.credit)) if resource.reflection?

    t("workspaces.memories.mentions.part.words")
  end

  # A file that is a part of its own, by what it is and says; one that says nothing goes by its number among its contributor's.
  def file_name(part)
    kind = files_said([ part ])
    said = part.word_file_descriptions.values.first.to_h.values.compact.first
    said ? t("memories.file_described", kind: kind, description: said) : t("memories.file_numbered", number: part.number_among_its_files, kind: kind)
  end

  # The form's errors, each linked to the choice it is about.
  def mention_form_errors(mention, people)
    mention.errors.map do |error|
      href = case error.attribute
      when :typed_name then "#mention_typed_name"
      when :mentioned_user_id then people.choices.any? ? "#mention_mentioned_user_id_#{people.choices.first.id}" : "#mention_typed_name"
      end
      { message: error.full_message, href: href }
    end
  end

  # A mention's name as a list on the memory shows it: the person's name in this community, or the name typed.
  def mentioned_name(mention, community:)
    return mention.typed_name if mention.mentioned_user.nil?

    credit_label(Memory::Credit.of(mention.mentioned_user, community: community))
  end
end
