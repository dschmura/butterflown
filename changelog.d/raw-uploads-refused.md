### Changed

- For a fork's own code: `create!` or `update!` with a raw `upload:` on a stored file is now refused. Use `StoredFile.create_sealed!`, or `seal_upload!` on a saved one; both encrypt the file before it's stored.
