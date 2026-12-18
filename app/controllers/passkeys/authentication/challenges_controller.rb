# frozen_string_literal: true

module Passkeys
  module Authentication
    # First half of signing in with a passkey: an unauthenticated challenge.
    # The second half is Authentication::SessionsController.
    class ChallengesController < ApplicationController
      allow_unauthenticated_access
      rate_limit to: 60, within: 3.minutes, only: :create,
        with: -> { render json: { error: t("sessions.create.rate_limited") }, status: :too_many_requests }

      def create
        render json: AuthenticateCeremony.options
      end
    end
  end
end
