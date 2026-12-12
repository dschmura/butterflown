### Added

- Images and PDFs uploaded to a document, and avatar and workspace logo originals, become stored files: cleaned of their metadata, with the original sealed and only the cleaned copy served from `/files`.
- Documents take SVG images, checked strictly and shown as a PNG.
- Workspace admins can lower the largest image, SVG and PDF their documents take, or turn a file type off, under File limits in workspace settings.
- A file's uploader gets a details page, reached from a Details link on their own ready card, to choose which details others see and to write its description, which becomes the alt text or the PDF link's name.
- The editor says why a file was not added: a type it does not take, a file type the workspace turned off, or a size over the limit.
- Older documents' images and PDFs, and older avatar and logo originals, move onto stored files through up to two jobs that run 10 minutes after a fork's next deploy.
- `config/queue.yml` gains a `stored_files` worker; a fork with its own queue config must copy it.
- A fork running the Hot Cell must rebuild and push its image, update the accessory's `image:` and run `kamal accessory reboot active_storage`; until then new files fail as unavailable.
- A fork upgrading should also work through the For-forks checklist, `/docs/developer/stored-files#for-forks`, for the merge points this list leaves out.

### Changed

- Stored files are served with a sandbox policy, a neutral file name and no content sniffing, and a PDF downloads as an attachment.
- Upload limits rise to 20 MB for images and 50 MB for PDFs, with 1 MB for SVG images, set in `config/stored_files.yml`, which a fork owns.
- The upload behind an avatar or workspace logo is kept as a sealed stored file; only its uploader can download the original.
- The global direct-upload route refuses every file, and a rich-text field without its own upload route shows no attach button.
- A file pasted from another document in the workspace is copied into the new one; one from another workspace, or one the writer cannot see, is refused with a message.
- A document says a file is being prepared, then shows it without a reload.
- An image embedded as a bare blob before stored files is served only as a metadata-stripped copy.
- With the Hot Cell on, stored files are cleaned in the cell; with it off, production logs a warning at boot, and the production image installs `exiftool` and `qpdf`.
- Document saves, uploads and copies are rate-limited per writer, and a save copies at most 20 files from other documents.
- A stored file counts as stuck 30 minutes after its processing starts, so a backlog delays files instead of failing them.
