### Changed

- Signing in with an OAuth provider no longer stores the provider's access and refresh tokens, which nothing read. The `oauth_token`, `oauth_refresh_token` and `oauth_expires_at` columns are ignored now and dropped in the next release, so deploy this release first. A fork that calls a provider's API keeps them: remove the `ignored_columns` line in `Authentication` and restore the three keys in `OauthIdentity#auth_attrs`. Clear or re-encrypt the stored values before adding `encrypts :oauth_token, :oauth_refresh_token`, since existing rows hold plaintext.
