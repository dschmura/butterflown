### Added

- `/up` logs an error when stored file originals were sealed with a key the app no longer has, and answers 503 for it when `unreadable_originals_fail_health_check` is on in `config/stored_files.yml`.
