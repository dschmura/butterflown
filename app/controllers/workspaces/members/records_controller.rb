module Workspaces
  module Members
    # One member's record as an admin reads it: their place here, their preset, and their moderation history, routed
    # like the queue. Never an admin's own. See /docs/developer/moderation.
    class RecordsController < ApplicationController
      include WorkspaceScoped
      include MemberAdmin

      def show
        authorize @membership, :moderation_history?
        @history = ::Moderation::History.new(@membership, viewer: Current.user, routing: routing)
        @acts_on_member = routing.acts_on_member?(Current.user, @membership.user_id)
      end
    end
  end
end
