# Learning who wrote an anonymous memory through one open item, with a reason; Memory#reveal_author_to! re-checks
# under the item's lock, and the name shows to that admin alone. See /docs/developer/moderation.
module RevealingAnAuthor
  extend ActiveSupport::Concern

  included do
    rate_limit to: ModerationItems::REVEALS_AN_HOUR, within: 1.hour, only: :create, scope: "reveals", name: "reveals",
      by: -> { Current.user.id },
      with: -> { redirect_to workspace_moderation_path(@workspace), alert: t("workspaces.moderation.reveals.rate_limited") }

    before_action :find_the_item
  end

  def new
    @reveal = AuthorReveal.new
  end

  def create
    @reveal = AuthorReveal.new(reason: params.dig(:author_reveal, :reason).to_s.strip)
    return ask_for_a_reason if @reveal.reason.blank?

    @item.memory_to_reveal.reveal_author_to!(Current.user, reason: @reveal.reason, through: @item)
    redirect_to item_page, notice: t("workspaces.moderation.reveals.done")
  rescue ActiveRecord::RecordInvalid
    already_handled
  end

  private

  # Once they know, the item's page says who: asking again would only log a second reveal.
  def find_the_item
    @item = authorize(find_item(item_kind, params[item_param]), :reveal?)
    redirect_to item_page if AuthorReveal.exists?(moderation_item: @item, revealed_by: Current.user)
  end

  def ask_for_a_reason
    @reveal.errors.add(:reason, :blank)
    render :new, status: :unprocessable_content
  end
end
