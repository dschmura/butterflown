module Workspaces
  # A community's people, and each person's page: the memories they shared and the ones that name them, as the
  # viewer can see them. Every memory read goes through Memory.visible_to. See /docs/developer/people.
  class PeopleController < ApplicationController
    include WorkspaceScoped

    def index
      authorize :person, :index?
      @people = @workspace.memberships.kept.includes(:user, :role).sort_by { |membership| [ membership.user.full_name.downcase, membership.id ] }
    end

    # Someone who has left, or isn't here, is not found, the same as an id that never was.
    def show
      authorize :person, :show?
      @person = @workspace.memberships.kept.includes(:user, :role).find(params[:id])
      found = Memory.featuring(@person.user, viewer: Current.user).where(workspace: @workspace)
        .includes(:author, workspace: :memberships).order(created_at: :desc, id: :desc)
      @pagy, page = pagy(found, limit: 20)
      @feed = Memory::Feed.new(page, viewer: Current.user)
    end
  end
end
