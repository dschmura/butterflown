### Security

- More uploads are encrypted before they're stored, not only once they've been cleaned: files added to a record's file slot, project logos, the originals of avatars and workspace logos, video posters and recording covers, and files brought over from before stored files.

### Changed

- For a fork's own code: `attach_poster` and `attach_cover` on a stored file now take an open picture file, not a blob.
