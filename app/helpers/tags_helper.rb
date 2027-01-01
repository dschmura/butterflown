# The words on a memory's Tags page and in its form. See /docs/developer/tags.
module TagsHelper
  Choice = Data.define(:id, :name)

  # What a tag is on, as a heading: the memory itself, a photo or a file, or whose reflection.
  def tag_target_heading(target)
    return t("workspaces.memories.tags.target.memory") if target.is_a?(Memory)
    if target.kind_photo?
      return photo_description(target) if target.alt_text.blank?

      return t("workspaces.memories.tags.target.photo", description: photo_description(target))
    end

    return t("workspaces.memories.tags.target.file", description: file_description(target)) if target.kind_file?

    t("workspaces.memories.tags.target.reflection", credit: credit_label(target.credit))
  end

  def photo_description(photo)
    photo.alt_text.presence&.truncate(60, separator: " ") || t("memories.photo_numbered", number: photo_number(photo))
  end

  # Its caption, or its number and kind until it has one, as on the form.
  def file_description(file)
    file.word_file_descriptions.values.first.to_h[:caption]&.truncate(60, separator: " ") ||
      t("memories.file_numbered", number: file.number_among_its_files, kind: files_said([ file ]))
  end

  # The same, inside a sentence.
  def tag_target_name(target)
    return t("workspaces.memories.tags.target.this_memory") if target.is_a?(Memory)

    tag_target_heading(target)
  end

  # The frame an item's tags stand in on the memory, and the box to change them opens in.
  def tags_frame_id(target) = "tags-on-#{target.is_a?(Memory) ? 'memory' : target.id}"

  # The community's words the box suggests: those the item doesn't carry already.
  def tag_suggestions(tags, target) = tags.choices.map(&:name) - tags.on(target).map { |tagging| tagging.tag.name }

  # The community's words used most that the viewer can see, to press into a line of tags: a few, since a photo's larger
  # view has them under each line. One with a comma in it would go in as two.
  def tag_words_used_here
    @tag_words_used_here ||= Tag.most_used_by(Current.user, community: Current.workspace, limit: 8).map(&:name).reject { |name| name.include?(",") }
  end

  # The community's words, after a first choice that picks none of them, so someone who means to type a new
  # one is never stuck with a word they chose.
  def tag_choices(tags) = [ Choice.new(id: "", name: t("workspaces.memories.tags.index.form.none")), *tags.choices ]

  # The word to show chosen: theirs when it was offered, otherwise none.
  def tag_choice_checked(tags, chosen_id)
    tags.choices.any? { |tag| tag.id.to_s == chosen_id.to_s } ? chosen_id.to_s : ""
  end

  # Each refusal links to the field it is about.
  def tag_form_errors(tagging, tags)
    tagging.errors.map do |error|
      href = case error.attribute
      when :name then "#tagging_name"
      when :tag_id then tags.choices.any? ? "#tagging_tag_id_#{tags.choices.first.id}" : "#tagging_name"
      end
      { message: error.full_message, href: href }
    end
  end
end
