### Added

- For a fork's own code: a model that includes `WritesRichTextFiles` has its older images moved into stored files, by the daily `StoredFile::RehomeJob` or when its text is next saved. `rehoming_workspace`, `rehoming_neighbours` and `rehomed_uploader` say where they go, who else may share them and who uploaded them. See [Files from before stored files](/docs/developer/stored-files#files-from-before-stored-files).
- For a fork's own code: `StoredFile::RehomeJob` saves the rich text and no longer the document holding it, so a document's `updated_at` stays as it was. Key cached text on the rich text. The errors it reports are now `StoredFile::RehomeJob::Failed`, with a `record_type` and `record_id` in place of `document_id`.
- A page open on a document shows its older images and PDFs as soon as they have been moved, without a reload.
