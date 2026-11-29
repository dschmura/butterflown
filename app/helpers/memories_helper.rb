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
end
