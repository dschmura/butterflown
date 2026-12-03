# My mentions: every mention of the signed-in person they can still see, by state, in every community they
# belong to. Only they answer them: approve, take their name off, put it back. See /docs/developer/mentions.
class MentionsController < ApplicationController
  ANSWERS = { "approve" => :approve!, "unname" => :unname!, "restore" => :restore! }.freeze

  def index
    @mentions = mine.includes(memory_resource: [ :rich_text_words, { memory: [ :author, { workspace: :memberships } ] } ])
      .order(created_at: :desc, id: :desc).group_by(&:state)
    # What they hid for themselves keeps its words out of this list too; the mention is still theirs to answer.
    hides = PersonalHide.where(user: Current.user)
    @hidden_memories = hides.where.not(memory_id: nil).pluck(:memory_id).to_set
    @hidden_parts = hides.where.not(memory_resource_id: nil).pluck(:memory_resource_id).to_set
  end

  # Not found for anyone else's mention, the same as for one that doesn't exist.
  def update
    mention = mine.find(params[:id])
    authorize mention
    answer = ANSWERS[params[:answer].to_s]
    return head :unprocessable_content if answer.nil?

    mention.public_send(answer)
    # Focus lands on the heading the mention moved under; the notice names the memory, read out by the toasts.
    flash[:focus] = "mentions-#{mention.state}"
    credit = helpers.credit_label(mention.memory_resource.memory.credit)
    redirect_to mentions_path, notice: { approve!: t(".approve", credit: credit), unname!: t(".unname", credit: credit), restore!: t(".restore", credit: credit) }.fetch(answer)
  end

  private

  def mine = Mention.of(Current.user)
end
