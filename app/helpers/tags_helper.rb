# The words on a memory's Tags page and in its form. See /docs/developer/tags.
module TagsHelper
  # What a tag is on, in a heading: the memory itself, or whose reflection.
  def tag_target_heading(target)
    return t("workspaces.memories.tags.target.memory") if target.is_a?(Memory)

    t("workspaces.memories.tags.target.reflection", credit: credit_label(target.credit))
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
