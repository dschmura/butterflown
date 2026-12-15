---
title: Stored Files
description: Every uploaded file gets one record, with its original kept encrypted and bound to that record, and the holding record says who may see it
keywords: stored files upload original encrypted sealed aes gcm nonce key rotation active record encryption processing revision sized copies crop queue serving byte range signed id stock routes refused rich text gps
---

# Stored Files

Stored files are being built: every uploaded file gets one record, with its original kept encrypted. This page grows as each part lands, and describes only what exists today.

## Sealed originals

`StoredFile::Original` (`app/models/stored_file/original.rb`) encrypts an original's bytes and decrypts them again. [Processing](#processing) seals each upload's raw bytes with it, and [Serving](#serving) opens it again for the original's download.

- **Cipher.** AES-256-GCM. Each encryption uses a fresh random 12-byte nonce, and the sealed bytes are the nonce, then the 16-byte authentication tag, then the ciphertext.
- **Key.** Derived from the app's Active Record encryption primary key, using the label `stored file originals`. The derived key is separate from anything Active Record encrypts itself.
- **Bound to its record.** The stored file's id is authenticated along with the bytes, so an original opens only under the record it was sealed for. Opening it under another id, or after any byte changed, raises `StoredFile::Original::Unreadable`.
- **Rotation.** The newest primary key encrypts. Every key the app still holds is tried, newest first, to decrypt, so adding a new primary key keeps older originals readable. An original sealed under a key the app no longer holds cannot be read.
- **Configuration.** With no Active Record encryption primary key configured, sealing raises Active Record's own configuration error rather than falling back to anything.

## The record and who may see a file

Each uploaded file is one `StoredFile` row (the `stored_files` table). It is not workspace-scoped and not audited, because an avatar belongs to no workspace and its details must never reach the activity log.

- **Where it lives.** `workspace_id` is optional. `holder_type` and `holder_id` name the record holding the file, and are both set or both empty (a database check). `uploader_id` is required, and a user who uploaded a file cannot be deleted while it exists.
- **What it is.** `kind` is `image` or `pdf`. `state` is `waiting`, `processing`, `ready` or `failed`, and `failure` is a column for the refusal key. `revision` is an integer, zero to start.
- **What it keeps.** `details` (extracted metadata) and `description` are encrypted at rest. `shown_details` and `edits` are JSON. `width` and `height` are integer columns.
- **Its bytes.** Three attachments: `upload` (the raw upload), `file` (the cleaned copy) and `original` (the sealed original). No blob backs two stored files; a partial unique index on `active_storage_attachments` enforces it.

A model holding stored files includes `HoldsFiles`, which gives it `has_many :stored_files` (destroyed with it) and the seams a fork overrides. Each default asks the holder's own records, never `Current.workspace`.

- `stored_file_owner(stored_file)` is the uploader.
- `stored_file_visible_to?(user, stored_file)` is the owner alone, unless the holder answers otherwise.
- `stored_file_original_for?(user, stored_file)` is the owner alone.
- `stored_file_limits` is `{}`: a holder's own lower limits.
- `stored_file_cropped?(stored_file)` is false: whether everyone sees the file cut to its owner's crop. `User` and `Workspace` answer true, for avatars and logos.

The four holders in the base:

- **`User`:** an avatar's original is visible to that user alone.
- **`Workspace`:** a logo file is visible to that workspace's current members. The original stays with its uploader.
- **`Project`:** a logo is visible to the members of the project's workspace, and to a client whose access reaches the project while its client area is on.
- **`Document`:** a figure is visible to a member of the document's project, or to a client of a project whose client area is on, when the document's resource is shown to clients.

An unclaimed file, with no holder yet, is visible to its uploader alone.

## Cleaning images

`StoredFile::Cleaning` (`app/models/stored_file/cleaning.rb`) turns an uploaded image into a clean copy. [Processing](#processing) calls it.

- **Entry point.** `StoredFile::Cleaning.clean_image(io, filename:)` returns a `Cleaned` value (`bytes`, `content_type`, `extension`, `width`, `height`) or raises `StoredFile::Cleaning::Refused`, whose `reason` is `:not_allowed`, `:too_many_pixels` or `:not_cleaned`.
- **What the bytes are.** The type is sniffed from the bytes alone, and the name is never consulted. Anything outside `ApplicationRecord::IMAGE_CONTENT_TYPES` (PNG, JPEG, GIF, WebP, HEIC, HEIF, AVIF) is refused as `:not_allowed`, so a PDF named `.jpg` is refused.
- **Pixel cap first.** The width and height come from the header, and an image over 100 megapixels is refused as `:too_many_pixels` before anything decodes it. libvips has no decode-time pixel limit to set, so the header read is the ceiling. A PNG whose header understates its data is not a way round it: libvips decodes only the declared size and ignores the rest.
- **The clean.** Active Storage's configured transformer (`ActiveStorage.variant_transformer`) turns the image upright, converts it to sRGB, keeps the first frame only, fits it within 4096 pixels on the longest side and strips all metadata. The result is a PNG when the image has an alpha channel and a JPEG when it has none.
- **Nothing left behind.** The output is checked by reading segments, never pixels. A JPEG with an APP1 or APP13 segment fails, and so does a PNG with an `eXIf`, `tEXt`, `zTXt` or `iTXt` chunk, or an `iCCP` chunk that is not an sRGB profile. A failing output is refused as `:not_cleaned`, never stored.
- **Where the header is read.** With the [Hot Cell](/docs/developer/hot-cell) on, the width, height and whether there is alpha come from the cell's `stored_files.images.header` operation, which loads the header with libvips and decodes no pixels. An answer without a size, or without saying whether there is alpha, is refused as `:not_cleaned`. With the cell off, libvips reads the header in the app process. Either way, a photo without alpha becomes a JPEG.
- **Only a stripping transformer.** Under any processor other than libvips, `strip: true` does nothing, so the upload is refused as `:not_cleaned` rather than kept raw.
- **Limits.** The pixel cap and the longest side come from `config/stored_files.yml` through `StoredFiles.config`. The size limits live in the same file, but `clean_image` does not apply them: processing checks the stored bytes against them. Read one as `StoredFiles.config.image[:size]`, because `size` is also a Hash method.

## Details

`StoredFile::Details` (`app/models/stored_file/details.rb`) reads what a file says about itself. [Processing](#processing) calls it.

- **Entry point.** `StoredFile::Details.extract(io, filename:)` returns a Hash keyed by `StoredFile::Details::FIELDS`: `taken_at`, `gps_latitude`, `gps_longitude`, `orientation`, `title`, `description`, `keywords`, `alt`, `author`, `copyright`, `location`, `event`, `width`, `height` and `filename`. A field the file lacks is left out.
- **Never kept.** Camera make and model, serial numbers (body or lens), owner names and every other tag outside those fields are never read into the result. The original file name is the one passed in, not read from the bytes.
- **Placeholders.** A description that is only a camera's placeholder (such as `OLYMPUS DIGITAL CAMERA` or `SONY DSC`) is dropped.
- **The date.** `taken_at` is the capture time as ISO 8601, with the file's UTC offset when it records one.
- **Only allowed types.** Bytes that exiftool does not identify as one of `StoredFile::UPLOAD_CONTENT_TYPES` record nothing.
- **Where it runs.** In the [Hot Cell](/docs/developer/hot-cell) when it is on, as the `stored_files.details.exiftool` operation, which takes no options and reads a fixed list of tags the cell owns (a spec keeps it equal to the app's). With the cell off it runs `exiftool` in the app process, killed after 10 seconds, with its warnings discarded.
- **When it can't.** If `exiftool` is not installed, fails, or the cell is unreachable, `extract` returns `{}` and never raises; a cell failure or an unexpected error is logged as a warning. A missing exiftool records nothing rather than failing an upload.
- **Encrypted, and hidden until shown.** A stored file's `details` are encrypted at rest. `shown_details_hash` holds only the fields its owner has chosen to show, and is `{}` until then. `show_detail!(field, by:)` and `hide_detail!(field, by:)` raise `StoredFile::NotOwner` unless `by` is the file's owner, and raise `ArgumentError` for a name that is not in `FIELDS`.

## Processing

`StoredFile::Processing` (`app/models/stored_file/processing.rb`) and `StoredFile::ProcessJob` take an uploaded image from `processing` to `ready` or `failed`. Nothing enqueues the job yet; the parts that claim uploads arrive in later changes.

- **Starting.** `begin_processing!` moves a `waiting` file to `processing` and answers its revision, and raises `StoredFile::NotWaiting` for a file in any other state. The caller then enqueues `StoredFile::ProcessJob.perform_later(stored_file, revision)`. `bump_revision!` moves the revision on, for an edit to call.
- **The order.** The job:
  1. Takes the row first. Unless the row is still `processing` at the job's revision, the job exits before reading any bytes, so a retry that finds it `ready` does nothing. A row still `processing` with no upload fails as `no_upload`.
  2. Fails a PDF as `not_allowed`: only images are processed so far.
  3. Copies the upload's bytes from storage, counting them, and refuses past `limit_for(:size)` as `too_large`. That is the size storage holds, not the size the browser declared.
  4. Cleans it (see [Cleaning images](#cleaning-images)) and reads its [details](#details), adding them to the details the record already holds, so a name set at upload stays.
  5. Seals the raw bytes as the blob that becomes `original`.
  6. Stores the cleaned copy as the blob that becomes `file`, named `file.jpg` or `file.png`, and makes its sized copies and, when the holder crops, its public copy. None of these blobs is attached yet.
  7. In one transaction, commits `ready`, with the details, `width` and `height` of the cleaned copy, `original_content_type` (sniffed from the bytes) and `original_key_fingerprint`, then attaches the blobs as `file` and `original`.
  8. Purges `upload`, only after the commit.
- **A later edit always wins.** The commit, and every refusal, writes only `WHERE state = 'processing' AND revision = ?`. When the row has moved on, by an edit or by another run that committed first, the job attaches nothing and writes nothing. It purges only its own unattached blobs and their variants, so the winner's `file` and `original` stay, and it leaves `upload` alone.
- **Refusals.** A refusal sets `state` to `failed` and `failure` to its key: `too_large`, `not_allowed`, `too_many_pixels`, `not_cleaned` or `no_upload`. Its upload is purged once that commits.
- **Limits.** `limit_for(key)` is the lower of the kind's value in `config/stored_files.yml` and the holder's `stored_file_limits` for that kind.
- **Sized copies.** `StoredFile::SIZES` is `[320, 640, 1280, 2048]`. `sized(width)` is the variant of `file` fitted within that width on both sides, with metadata stripped, and raises `ArgumentError` for any other width. All four are made once, through Active Storage's configured transformer, so in the cell when it is on.
- **The public copy.** For a file whose holder answers `stored_file_cropped?`, `public_variant` is `file` cut to `edits["crop"]` (`x`, `y`, `w`, `h`, in `file`'s own pixels), or to a centred square when the crop is missing or does not fit. A file any other record holds has none.
- **The queue.** The job runs on `stored_files`, polled by a worker of its own with one thread (see [Background Jobs](/docs/developer/background-jobs)). Solid Queue's `limits_concurrency` holds a second job for the same stored file while one runs, for up to 30 minutes, when a row still processing counts as stuck. A job whose stored file is gone is discarded.
- **Unexpected errors.** Any other error, such as a missing Active Record encryption key, raises. Solid Queue records the failed job, and the row stays `processing`.
- **Stuck rows.** `StoredFile.stuck` is the rows still `processing` whose `updated_at` is more than 30 minutes old. Nothing sweeps them yet.

## Serving

`StoredFilesController` serves a stored file at `GET /files/:id`, and `StoredFiles::OriginalsController` serves its original at `GET /files/:id/original`. The `:id` is the file's signed id for the purpose `:stored_file`: `stored_file_path(file.signed_id(purpose: :stored_file), size: 640)`.

- **Signed in, and ready.** The routes need a signed-in user. Only a `ready` file is served; a file in any other state is not found, even when bytes are already attached to it.
- **Who may see it.** `StoredFilePolicy#show?` asks `visible_to?`, and so the holder (see [The record and who may see a file](#the-record-and-who-may-see-a-file)). A signed-in user the holder does not let see it gets not found, never a redirect. A request spec covers a member of another workspace for each of the four holders, and a client with and without access to a document.
- **Every answer.** `Cache-Control: private, no-store` and `X-Content-Type-Options: nosniff`, on refusals too. The file goes out under a neutral name, `file.jpg` or `file.png`, never its uploaded one.
- **Byte ranges.** `Accept-Ranges: bytes`. One range is answered with 206 and that range's bytes; several get the whole file with 200; a range past the end gets 416. The body is written by hand, not through `ActiveStorage::Streaming`, which would send the stored name and turn on `ActionController::Live`.
- **Sizes only.** `?size=` takes one of `StoredFile::SIZES` and serves the sized copy [processing](#processing) made. Any other width, or a copy that no longer exists, is not found. Nothing is transformed on request.
- **The original.** `StoredFilePolicy#original?` asks `original_for?`. The original is decrypted and always sent as an attachment named `original` with the extension of `original_content_type` (`original.bin` when unknown), in that type. An SVG original also gets `Content-Security-Policy: sandbox`. An original that does not open is not found, with a warning in the log.

### Active Storage's stock routes

`RefusesStoredFileBlobs`, included by `config/initializers/stored_file_blobs.rb` into the stock blob and representation controllers (redirect and proxy), answers not found:

- for a blob attached to a `StoredFile` (`file`, `original` or `upload`), for any representation of it, and for a variant's own blob made from one. It refuses before the stock controller processes a variant, so a refused request never makes one.
- for an image a rich text embeds as a bare blob, from before stored files, and for a variant's own blob made from one: on both blob routes, and on the representation proxy route for any variation, stripping or not. These can still carry GPS until they are re-homed. The stock proxy controller marks every answer cacheable publicly forever, and the base app never links a proxy route.

A representation of such an image is served only through the representation redirect route, and only when its variation strips metadata (`saver: { strip: true }`), and under the neutral name `file` with the variant's extension. `RichTextImage.path` (`app/models/rich_text_image.rb`) builds that address, named `file` with the image's extension. `app/views/active_storage/blobs/_blob.html.erb` draws images from it and shows no file name (a writer's own caption stays). A file it does not draw as an image is labelled by kind and size, such as `PDF, 1.2 MB`. `config/initializers/action_text_rendering.rb` keeps the `url` and `filename` attributes out of the rich text readers see. The editor still receives both, with the `url` replaced by `RichTextImage.path` in the editor's HTML. Showing the edit page writes nothing. Lexxy saves the `url` its image was drawn from, though, so once a writer saves the document, the stored body holds the stripping address instead of the raw one.

A pre-stored-files image's stored `url` therefore has one of two shapes, and re-homing must recognise both:

- the raw blob address it was uploaded with, `/rails/active_storage/blobs/redirect/<signed blob id>/<name>`, until the document is saved again from the editor;
- `RichTextImage.path`'s address after that, `/rails/active_storage/representations/redirect/<signed blob id>/<variation key>/file.<ext>`, whose variation is `resize_to_limit: [1024, 768]` with `saver: { strip: true }`.

Either way, the attachment's `sgid` names the blob.

A rich-text attachment that is not an image is left to the stock routes.
