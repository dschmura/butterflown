### Added

- An admitted access request can sign up through an OAuth provider that verified the email.

### Security

- An OAuth provider whose registry entry declares no `verified_email` signal, or opts out with nil, no longer vouches for an email. It never auto-links to an existing account: signed out, signing in through it with an address that already has an account fails, or is refused as sign-ups closed under invite-only. Signing up through it creates a pending, unverified account only when sign-ups are open or the visitor carries a parked invitation or join link.
- A fork that added an OAuth provider must declare `verified_email` (with its `verified_email_scope`), or set it to nil to opt out. See [OAuth Security](/docs/developer/security#oauth-security).
