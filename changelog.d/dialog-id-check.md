### Added

- A code-smell spec fails for a dialog, sheet or drawer in `app/` with no `id`, or a random one. If it names yours, pass an `id` that stays the same on every render, such as `id: dom_id(record, :remove)`.
