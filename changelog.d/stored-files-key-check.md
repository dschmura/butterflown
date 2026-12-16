### Added

- `bin/rails deploy:check` and `bin/rails stored_files:check_keys` refuse while a stored file's upload or original was sealed with a key the app no longer has.
- A file refused because the app no longer has its key keeps its encrypted upload instead of losing it. Put the key back, then clean it again from a console with `stored_file.reprocess!(by: stored_file.owner)`.
