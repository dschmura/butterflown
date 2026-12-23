### Fixed

- `bin/rails db:migrate` no longer rewrites `db/cable_schema.rb` when nothing changed; the committed file is in the current Rails format.
