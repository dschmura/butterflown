module MemoriesHelper
  # How many of a memory's photos its page shows; the viewer goes through them all.
  PHOTOS_SHOWN = 6

  # The words a credit reads as: a name, a former member with or without one, or a community member.
  def credit_label(credit)
    return t("memories.credit.anonymous") if credit.anonymous?
    return t("memories.credit.former_member") if credit.name.nil?

    credit.former_member? ? t("memories.credit.former_member_named", name: credit.name) : credit.name
  end

  # A question asked on Memories, by its place in the list. An address can carry any number, or none.
  def prompt_question(number)
    t("workspaces.memories.prompt.questions")[number.to_i] if number.to_s.match?(/\A\d{1,2}\z/)
  end

  # Initials, never the person's picture: a Gravatar's address holds a hash of their email. See /docs/developer/screens.
  def credit_initials(credit, class: nil)
    ui :avatar, fallback: credit.initials, size: :sm, class: binding.local_variable_get(:class), data: { initials: "" } if credit.initials
  end

  # A photo's description, or words that say it has none yet: only its author sees one like that.
  def photo_alt(photo) = photo.alt_text.presence || t("memories.photo_undescribed")

  # The words under a photo: this memory's caption for it, or its own, which a screen reader has just said for the picture.
  def photo_caption(photo, margin: nil)
    words = photo.body.presence || photo.alt_text.presence or return

    tag.p words, class: [ "max-w-prose font-serif text-base italic wrap-anywhere text-text-heading", margin ],
          data: { photo_caption: "" }, aria: { hidden: (true if photo.body.blank?) }
  end

  # A written part's opening words or, when it holds only files, what they are; one that only places a photo or a file, that.
  def words_excerpt(part, length:)
    text = part.body.to_s.squish
    return text.truncate(length, separator: " ") if text.present?

    files_said([ part ]).presence || first_placed(part)
  end

  # What kinds of file some parts hold, and how many of each: "A video, 2 PDFs".
  def files_said(parts)
    parts.flat_map(&:word_file_kinds).tally.map { |kind, count| word_files_label(kind, count) }.join(", ")
  end

  # The same where several are told apart: one not described yet goes by its number among its contributor's.
  def photo_name(photo) = photo.alt_text.presence || t("memories.photo_numbered_undescribed", number: photo_number(photo))

  def photo_number(photo)
    @photo_ids ||= {}
    ids = @photo_ids[[ photo.memory_id, photo.contributor_id ]] ||= photo.ids_among_its_photos
    ids.index(photo.id).to_i + 1
  end

  # After what a card's link shows: who, any content warning, or the opening words of one with no title. The day it was
  # added too if the card says so; a day of some kind when nothing else tells it from its author's others.
  def memory_card_context(entry, title:, added:)
    who = t("workspaces.memories.read_context", credit: credit_label(entry.memory.credit)) if title
    happened = entry.description&.happened unless entry.warning
    dated = added || (title.nil? && (entry.warning || entry.words.nil?))
    who_and_when = "#{who}#{", #{(happened unless added) || l(viewer_day(entry.memory.created_at), format: :long)}" if dated}"
    return who_and_when + t("workspaces.memories.read_warning", label: entry.warning) if entry.warning
    return who_and_when if title || entry.words.nil?

    who_and_when + t("workspaces.memories.read_words", words: words_excerpt(entry.words, length: 48))
  end

  # One that stands with the memory's other photos: a warning of its own keeps a photo apart, folded.
  def photo_in_the_open?(part, warned_above:)
    part.kind_photo? && part.ready_to_serve? && (warned_above || part.content_warning.blank?)
  end

  # On its author's own page, while nobody else can see it.
  def may_share_with_others?(memory)
    memory.visibility == "only_me" && policy(memory).update? && !memory.held_by_moderation?
  end

  # Who sees it, for whoever is reading. A name in it lets that person see it too, once it is shared.
  def memory_audience_line(memory)
    yours = memory.author_id == Current.user&.id
    return t("workspaces.memories.side.audience_hidden") if yours && Flag.holding(memory).exists?

    case memory.visibility
    when "only_me" then t("workspaces.memories.side.audience_only_me")
    when "specific_people" then yours ? t("workspaces.memories.side.audience_yours") : t("workspaces.memories.side.audience_theirs")
    else
      name = memory.workspace.name
      # Always with those named, who may be guests: said only when one is, it would tell that someone was.
      return t("workspaces.memories.side.audience_guests", community: name) if memory.visible_to_guests?

      yours ? t("workspaces.memories.side.audience_community_yours", community: name) : t("workspaces.memories.side.audience_community", community: name)
    end
  end

  def posted_on(record)
    time_tag record.created_at, l(viewer_day(record.created_at), format: :long)
  end

  # A memory's or a reflection's form summary: each error once, in plain words, linked to its field, a part's
  # errors at the index the form gave it. A reflection's form passes its own scope, and names no people.
  def memory_form_errors(memory, indexed_parts, people, scope: "memory")
    own = memory.errors.reject { |error| error.attribute.to_s.start_with?("resources.", "own_resources.", "accesses.") }.map do |error|
      { message: error.full_message, href: memory_error_anchor(error.attribute, people) }
    end
    named = picked_people_errors(memory).map { |message| { message: message, href: memory_error_anchor(:person_ids, people) } }
    parts = indexed_parts.flat_map do |part, index, number|
      part.errors.map do |error|
        message = number ? t("workspaces.memories.form.photo_error", number: number, message: error.full_message) : error.full_message
        { message: message, href: "##{scope}_own_resources_attributes_#{index}_#{part_error_field(part, error.attribute)}" }
      end
    end
    own + named + parts
  end

  # A photo's date is asked for in several boxes: the one at fault.
  def part_error_field(part, attribute)
    fault = part.moment.errors.attribute_names.first if attribute == :taken_on
    fault ? "moment_attributes_#{fault}" : attribute
  end

  # A picked person's error is a whole sentence of its own, about the person rather than a field.
  def picked_people_errors(memory)
    accesses = memory.respond_to?(:accesses) ? memory.accesses : []
    accesses.flat_map { |access| access.errors.map(&:message) }.uniq
  end

  # Held at the foot of the window from edge to edge: the border image paints outside the column without widening
  # the page. Let go on a phone while something else in the form is typed in or tabbed to, on a very short window, and while one photo is open.
  SAVE_BAR = "sticky noscript:static bottom-0 z-20 flex flex-wrap items-center gap-x-4 gap-y-2 bg-surface-raised py-3 " \
    "[border-image:linear-gradient(to_bottom,var(--color-border)_1px,var(--color-surface-raised)_1px)_fill_0//0_100vw] " \
    "[@media(height<30rem)]:static group-has-[[data-mode=one]]/form:hidden! " \
    "max-sm:group-has-[:focus-visible:not([data-save-bar]_*)]/form:static".freeze

  def save_bar_classes(...) = token_list(SAVE_BAR, ...)

  # A season or a month to choose, each under its own heading; a day is only asked for beside a month.
  def moment_parts
    seasons = Memory::Moment::SEASONS.keys.map { |season| [ t("memories.moment.seasons").fetch(season.to_sym), season ] }
    months = Memory::Moment::MONTHS.map { |number| [ Memory::Moment.month_name(number.to_i), number, { data: { month: "" } } ] }
    { t("workspaces.memories.form.when.seasons") => seasons, t("workspaces.memories.form.when.months") => months }
  end

  # Around a dialog of the form's: it rises from the foot of a phone, and without script stands open in its place.
  FORM_DIALOG_PLACE = "[&_dialog]:max-h-none [&_dialog]:text-text-body max-sm:[&_dialog]:mt-auto max-sm:[&_dialog]:mb-0 max-sm:[&_dialog]:p-0 max-sm:[&_[data-modal-target=panel]]:rounded-b-none " \
    "noscript:[&_dialog]:static noscript:[&_dialog]:block noscript:[&_dialog]:p-0 noscript:[&_[data-modal-target=panel]]:max-h-none " \
    "noscript:[&_[data-modal-target=panel]]:opacity-100 noscript:[&_[data-slot=close]]:hidden".freeze

  def form_dialog_place_classes(...) = token_list(FORM_DIALOG_PLACE, ...)

  # What the form's script needs to say what was chosen in each dialog.
  def memory_row_words
    t("workspaces.memories.form.row_answers").merge(you: t("workspaces.memories.form.audience_line.you"))
  end

  # What the form's script needs to say who will see the memory: its words, whom the author named, and who sees it now.
  def memory_audience_data(memory)
    guests = memory.workspace.memberships.kept.joins(:role).where(roles: { slug: Membership::Preset::GUEST_ROLE_SLUG }).pluck(:user_id)
    named = memory.named_by_author.sort_by(&:full_name).map { |person| { id: person.id, name: person.full_name, guest: guests.include?(person.id) } }

    { memory_audience_words_value: t("workspaces.memories.form.audience_line"), memory_audience_named_value: named,
      memory_audience_guests_value: guests, memory_audience_saved_value: (memory.visibility_in_database if memory.persisted?).to_s }
  end

  private

  def first_placed(part)
    ids = part.placed_ids
    placed = MemoryResource.visible_to(Current.user).where(id: ids).reject { it.content_warning.present? }.min_by { ids.index(it.id) } if ids.any?
    return "" unless placed

    placed.kind_photo? ? photo_alt(placed) : files_said([ placed ])
  end

  def word_files_label(kind, count)
    case kind
    when "audio" then t("memories.word_files.audio", count: count)
    when "image" then t("memories.word_files.image", count: count)
    when "pdf" then t("memories.word_files.pdf", count: count)
    when "video" then t("memories.word_files.video", count: count)
    end
  end

  def memory_error_anchor(attribute, people)
    case attribute.to_sym
    when :base then nil
    when :person_ids then people.any? ? "#memory_person_ids_#{people.first.id}" : "#memory_visibility_specific_people"
    when :who_ids then people.any? ? "#memory_who_ids_#{people.first.id}" : "#memory_who_others"
    when :visibility then "#memory_visibility_only_me"
    when /\Amoment\.(\w+)\z/ then "#memory_moment_attributes_#{$1}"
    else "#memory_#{attribute}"
    end
  end
end
