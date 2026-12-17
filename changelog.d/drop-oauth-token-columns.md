### Removed

- The unused `oauth_token`, `oauth_refresh_token` and `oauth_expires_at` columns on `authentications` are dropped (migration included), and the values in them are deleted. Deploy RELEASE_TAG_TBD, which stops writing them, before this release: deploying both at once can fail sign-ups and OAuth sign-ins mid-deploy. A fork that kept the tokens deletes this migration and `spec/db/no_oauth_token_columns_spec.rb`, and keeps the three column lines in `db/schema.rb`. Backups taken before this release hold the old tokens until they age out.
