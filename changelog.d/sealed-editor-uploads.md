### Security

- A file added in the editor is encrypted before it's stored, not only once its document is saved and the file is cleaned.

### Changed

- Files added in the editor now pass through the app's own server, even when they're stored in a bucket. If a proxy stands in front of the app, it must allow your largest upload and the time it takes to send.
- An upload to an app run from the shipped image may now take up to 15 minutes to arrive, instead of 30 seconds. An app behind Kamal's own proxy wasn't cut off at 30 seconds, since that proxy collects a request before passing it on.
- If you roll back, the old version refuses uploads that are still waiting or being prepared, and people must send them again. Let the stored files queues empty before you roll back.
