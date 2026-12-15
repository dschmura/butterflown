### Added

- Documents take audio recordings: each is cleaned of its metadata, plays in the page labelled with its length, and keeps its sealed original for its uploader.
- Documents take video once an app sets `video.enabled` in `config/stored_files.yml`; it ships off.
- A video's owner picks its poster, from a frame or an uploaded image, and a recording's owner picks its track or shows its cover art, from the details page.
- A recording's chapters are listed on its details page, and a video's seek its player.
- A record of a fork's own can hold one file in a named slot (`holds_file`), replaced only once the new one is ready.
- A second Hot Cell, `media`, cleans recordings; production refuses audio and video until it runs (`/docs/developer/hot-cell#turn-on-the-media-cell`).
- `config/queue.yml` gains `stored_files_media` and `stored_files_video` workers, and `config/stored_files.yml` gains `audio`, `video` and `caption` sections; a fork with its own copies adds them by hand, and a file type with no section is off.

### Changed

- An old PDF, recording or video embedded before stored files answers 404 until it is re-homed, instead of being served raw; a daily job re-homes what is left in documents.
- Downloading originals is limited to 20 in 3 minutes per user, and a writer can have at most ten recordings and two videos waiting at once.
