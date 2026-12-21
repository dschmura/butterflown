# The OAuth provider's payload in the app's own words, so callers don't reach into the auth hash.
# Parsing only: no persistence and no framework state.
class OauthIdentity
  def initialize(auth_hash)
    @auth_hash = auth_hash
  end

  def provider
    OmniauthAdapters.normalize_provider(@auth_hash.provider)
  end

  # Human-facing provider label ("Google", "GitHub") for flash copy.
  def provider_name
    Authentication.display_name_for(provider)
  end

  def uid
    @auth_hash.uid
  end

  def email
    @auth_hash.info.email
  end

  # The one definition of a provider-verified email: auto-link, auto-verify and admitted sign-up rest on it.
  # A provider vouches only through a declared verified_email signal; nil opts out, and an explicit false never vouches.
  def email_verified?
    verified_email_signal? && @auth_hash.info.email_verified != false
  end

  def first_name
    @auth_hash.info.first_name.presence || @auth_hash.info.name&.split&.first || "User"
  end

  def last_name
    @auth_hash.info.last_name.presence || @auth_hash.info.name&.split&.last || "User"
  end

  def auth_attrs
    return {} if @auth_hash.info.image.blank?

    { avatar_url: @auth_hash.info.image }
  end

  private

  def verified_email_signal?
    Rails.configuration.x.oauth_providers.any? do |strategy, config|
      OmniauthAdapters.normalize_provider(strategy.to_s) == provider && config[:verified_email].present?
    end
  end
end
