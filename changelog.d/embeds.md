### Added

- A YouTube, Vimeo or SoundCloud link pasted in the document editor becomes a titled stand-in. Nothing loads from the provider until a reader opens the player. A fork turns it on by copying the `embed` section into its own `config/stored_files.yml`.

### Changed

- The content security policy's `frame-src` allows the players of those three sites, and still no others.
