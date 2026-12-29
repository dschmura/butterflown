module Workspaces
  # A community's photos together, each under the memory it is on, inside what the viewer can see, narrowed by tag,
  # by person and by year. See /docs/developer/browsing.
  class GalleriesController < ApplicationController
    include WorkspaceScoped
    include FiltersByTag

    # Words offered at most, the most used first; one already chosen is offered whatever its use.
    TAGS_OFFERED = 200

    def show
      authorize :memory, :index?
      @chosen_tags = tags_asked_for
      @person = person_asked_for
      @years = years_asked_for
      gallery = Memory::Gallery.new(@workspace, viewer: Current.user, tags: @chosen_tags, person: @person&.user, years: @years)
      @pagy, page = pagy(gallery.memories.includes(:author, workspace: :memberships), limit: 12)
      @groups = gallery.groups(page)
      @tags = (Tag.most_used_by(Current.user, community: @workspace, limit: TAGS_OFFERED) | @chosen_tags).sort_by(&:normalized_name)
      @years_offered = (gallery.years_offered | [ @years&.begin, @years&.end ].compact).sort
      @people = policy(:person).index? ? people.sort_by { |membership| [ membership.user.full_name.downcase, membership.id ] } : []
    end

    private

    # Either end may be left open, and the two may come the wrong way round. What isn't a year asks for nothing.
    def years_asked_for
      from, to = params.values_at(:from, :to).map { |year| year.to_i if year.to_s.match?(/\A[1-9]\d{3}\z/) }
      return if from.nil? && to.nil?

      from && to ? Range.new(*[ from, to ].minmax) : Range.new(from, to)
    end

    def people = @workspace.memberships.kept.includes(:user)

    # As their own page answers: for members only, and someone who isn't here is not found.
    def person_asked_for
      return if params[:person].blank?

      authorize :person, :show?
      people.find(params[:person].to_s)
    end
  end
end
