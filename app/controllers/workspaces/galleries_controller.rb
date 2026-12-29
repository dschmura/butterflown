module Workspaces
  # A community's photos together, each under the memory it is on, inside what the viewer can see, narrowed by tag
  # and by person. See /docs/developer/browsing.
  class GalleriesController < ApplicationController
    include WorkspaceScoped
    include FiltersByTag

    # Words offered at most, the most used first; one already chosen is offered whatever its use.
    TAGS_OFFERED = 200

    def show
      authorize :memory, :index?
      @chosen_tags = tags_asked_for
      @person = person_asked_for
      gallery = Memory::Gallery.new(@workspace, viewer: Current.user, tags: @chosen_tags, person: @person&.user)
      @pagy, page = pagy(gallery.memories.includes(:author, workspace: :memberships), limit: 12)
      @groups = gallery.groups(page)
      @tags = (Tag.most_used_by(Current.user, community: @workspace, limit: TAGS_OFFERED) | @chosen_tags).sort_by(&:normalized_name)
      @people = policy(:person).index? ? people.sort_by { |membership| [ membership.user.full_name.downcase, membership.id ] } : []
    end

    private

    def people = @workspace.memberships.kept.includes(:user)

    # As their own page answers: for members only, and someone who isn't here is not found.
    def person_asked_for
      return if params[:person].blank?

      authorize :person, :show?
      people.find(params[:person].to_s)
    end
  end
end
