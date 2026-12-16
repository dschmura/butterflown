### Security

- A file added in the editor is encrypted before it's stored, not only once its document is saved and the file is cleaned.

### Changed

- Files added in the editor now pass through the app's own server, even when they're stored in a bucket. If a proxy stands in front of the app, it must allow your largest upload and the time it takes to send.
