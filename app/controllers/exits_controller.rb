# A former member's own pages: one per community they left or were removed from, holding their memories and their
# reflections there for 90 days. Someone else's, or one past its time, is not found. See /docs/developer/leaving.
class ExitsController < ApplicationController
  def index
    @exit_pages = ExitPage.all_for(Current.user)
  end

  def show
    @exit_page = ExitPage.find(Current.user, params[:slug])
  end
end
