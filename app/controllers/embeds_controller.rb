# The page that holds an embed's player, which a document also loads in place. See /docs/developer/embeds.
class EmbedsController < ApplicationController
  rescue_from Pundit::NotAuthorizedError, with: :not_found

  def show
    @embed = Embed.find_signed(params[:id], purpose: :embed) or return not_found
    authorize @embed
    not_found if @embed.state == "unavailable"
  end

  private

  def not_found = head(:not_found)
end
