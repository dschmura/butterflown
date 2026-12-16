### Added

- `bin/rails stored_files:check_keys` refuses while a stored file's upload or original was sealed with a key the app no longer has, and lists the files. Run it on the server, since it counts the database it runs against. `bin/rails deploy:check` refuses too when it runs in production, and only warns elsewhere.
- A file refused because the app no longer has its key keeps its encrypted upload instead of losing it. Put the key back, run `stored_files:check_keys` to list those files, then clean each again from a console with `stored_file.reprocess!(by: stored_file.owner)`.
