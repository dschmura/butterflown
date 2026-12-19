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

  # Providers may explicitly mark the supplied email unverified (Google sets
  # info.email_verified: false for unverified accounts). Only an explicit false
  # gates — providers that don't expose the field (e.g. GitHub) are treated as
  # implicitly verified. Auto-verify / auto-link is refused when this is false,
  # since an attacker-controlled unverified account would otherwise enable
  # account takeover.
  def email_verified?
    @auth_hash.info.email_verified != false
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
end
