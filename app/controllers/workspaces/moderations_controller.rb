module Workspaces
  # The moderation queue: what one admin has to handle in this community, routed by Moderation::Queue exactly as
  # each item's own page and the log are. See /docs/developer/moderation.
  class ModerationsController < ApplicationController
    include WorkspaceScoped

    def show
      authorize :moderation, :show?
      @queue = ::Moderation::Queue.new(@workspace, Current.user)
    end
  end
end
