### Fixed

- `bin/rails users:recheck_gravatars` checks Gravatar again for everyone marked as having none. Run it once after upgrading, so people whose check timed out before v2026.12.17-4 get their Gravatar option back.
