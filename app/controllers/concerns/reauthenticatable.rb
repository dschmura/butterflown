module Reauthenticatable
  extend ActiveSupport::Concern

  private

  # Gate a sensitive action behind a recent proof of a factor. As a
  # before_action it halts the request and sends the user to the interstitial;
  # after they prove a factor they land back on the page they came from and
  # retry the action, now within the reauth window.
  #
  # No-op when reauth is disabled (config/initializers/sessions.rb) so a fork
  # can turn the friction off without editing every gated controller.
  # `force:` opts a gate out of that switch: passkey enrollment stays gated
  # even when the fork disables reauth, because enrollment mints a durable
  # credential and revokes nothing (2026-08-12 reauth-defaults panel).
  def require_reauthentication!(force: false)
    return if !force && !Rails.configuration.x.session.reauth_enabled
    return if Current.session&.reauthenticated?

    store_reauthentication_return_to
    keep_typed_until_confirmed
    email_reauthentication_code
    respond_to do |format|
      format.html { redirect_to new_settings_reauthentication_path }
      # XHR factor flows (passkey enrollment) get a signal to navigate rather
      # than an HTML redirect their fetch() can't follow.
      format.json do
        render json: { reauth_required: true, redirect_to: new_settings_reauthentication_path },
               status: :forbidden
      end
    end
  end

  # Only for a press: a browser may load a page ahead of a click. Never over a code that still works,
  # so repeated presses can't fill an inbox.
  def email_reauthentication_code
    return if request.get? || request.head?
    return unless Current.user.available_reauth_factors == [ :email ]
    return if ReauthenticationChallenge.pending_for?(Current.user)

    ReauthenticationMailer.code(Current.user, ReauthenticationChallenge.issue_for(Current.user)).deliver_later
  end

  # Return the user to the page they triggered the action from. Mutations
  # return to a same-origin referer — their own path isn't a useful landing,
  # there's nothing to retry there. A GET-gated page returns to itself via
  # request.fullpath (mirrors Authenticatable#request_authentication's
  # GET-correct form for the sign-in gate), so a stale-session visit lands
  # back on the page that gated it, not on profile settings.
  #
  # request.head? matters here: HEAD routes to the same action as GET, so a
  # bare `get?` check would send HEAD down the mutation branch instead
  # (Brakeman: VerbConfusion).
  def store_reauthentication_return_to
    session[:repeat_after_reauthentication] = !(request.get? || request.head?)
    session[:return_to_after_reauthentication] = if request.get? || request.head?
      request.fullpath
    else
      referer_path = begin
        url_from(request.referer)&.then { |uri| URI(uri).request_uri }
      rescue URI::InvalidURIError
        nil
      end
      referer_path.presence || edit_settings_profile_path
    end
  end

  # Session cookies hold 4 KB, so anything long is left to be typed again.
  def keep_typed_until_confirmed
    typed = typed_to_keep
    session[:typed_before_reauthentication] = (typed if typed.to_json.bytesize <= 1.kilobyte)
  end

  # Override to return what the stopped form held, as a hash. Never a password. It comes back in
  # `flash[:typed]` on the page the person returns to.
  def typed_to_keep = nil

  # A stopped press isn't replayed, so say to make it again. Opening a page needs no such word.
  def ask_for_the_press_again
    return unless session.delete(:repeat_after_reauthentication)

    flash[:notice] = t("settings.reauthentications.create.confirmed")
    flash[:typed] = session.delete(:typed_before_reauthentication)
  end

  def reauthentication_return_to
    session.delete(:return_to_after_reauthentication).presence || edit_settings_profile_path
  end
end
