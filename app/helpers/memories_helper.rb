module MemoriesHelper
  # The words a credit reads as: a name, a former member with or without one, or a community member.
  def credit_label(credit)
    return t("memories.credit.anonymous") if credit.anonymous?
    return t("memories.credit.former_member") if credit.name.nil?

    credit.former_member? ? t("memories.credit.former_member_named", name: credit.name) : credit.name
  end

  def posted_on(record)
    time_tag record.created_at, l(record.created_at.to_date, format: :long)
  end

  # The memory form's error summary: each error once, in plain words, linked to the field that carries it.
  # A part's errors come from the part itself, at the index the form gave it.
  def memory_form_errors(memory, indexed_parts, people)
    own = memory.errors.reject { |error| error.attribute.to_s.start_with?("resources.", "own_resources.", "accesses.") }.map do |error|
      { message: error.full_message, href: memory_error_anchor(error.attribute, people) }
    end
    # A named person's error is a whole sentence of its own, about the person rather than a field.
    named = memory.accesses.flat_map { |access| access.errors.map(&:message) }.uniq.map do |message|
      { message: message, href: memory_error_anchor(:person_ids, people) }
    end
    parts = indexed_parts.flat_map do |part, index, number|
      part.errors.map do |error|
        message = number ? t("workspaces.memories.form.photo_error", number: number, message: error.full_message) : error.full_message
        { message: message, href: "#memory_own_resources_attributes_#{index}_#{error.attribute}" }
      end
    end
    own + named + parts
  end

  private

  def memory_error_anchor(attribute, people)
    case attribute.to_sym
    when :base then nil
    when :person_ids then people.any? ? "#memory_person_ids_#{people.first.id}" : "#memory_visibility_specific_people"
    when :visibility then "#memory_visibility_only_me"
    else "#memory_#{attribute}"
    end
  end
end
