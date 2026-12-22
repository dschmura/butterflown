# Single home for OAuth provider knowledge (#312): CSP form-action,
# omniauth.rb, and oauth_helper.rb all derive from it, and the `0_` prefix
# loads it before those consumers. A provider change must also update the
# cross-check hash in spec/initializers/content_security_policy_spec.rb —
# see /docs/developer/security (OAuth Security).
Rails.application.config.x.oauth_providers = {
  google_oauth2: { name: "Google", icon: "google", form_action_host: "https://accounts.google.com",
                   verified_email: "info.email_verified; the strategy drops an address Google has not verified",
                   verified_email_scope: "email" },
  github:        { name: "GitHub", icon: "github", form_action_host: "https://github.com",
                   verified_email: "the strategy returns only the primary verified address under the user:email scope",
                   verified_email_scope: "user:email" }
}.freeze
