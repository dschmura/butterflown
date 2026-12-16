### Added

- For a fork's own code: a model holding stored files decides who may copy them into other writing, by overriding `stored_file_copyable_by?(user, stored_file)`. By default, whoever can see a document may still copy its figures. See [Who may copy a file](/docs/developer/stored-files#who-may-copy-a-file).
- For a fork's own code: a model of its own that writes rich text with files needs a `file_not_copyable` message beside the others it copied from the document's. See [Images in a Rich-Text Field](/docs/developer/rich-text-images).

### Changed

- For a fork's own code: writing that names a logo the writer can see is now refused with `:file_not_copyable`. It was `:file_not_visible`.
