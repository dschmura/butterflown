---
title: How Files Are Kept Safe
description: The security architecture for uploaded files, from what can go wrong to each defence, where the trust boundaries are, and what is not protected
keywords: security architecture threat model upload sealed encrypted aes gcm key rotation sandbox csp signed id visibility policy hot cell trust boundary original
---

# How Files Are Kept Safe

An uploaded file is untrusted twice over. It can attack the server that opens it, and it can give away things about the person who sent it. This page says what the app does about both, and where the protection stops. Each kind of file has its own page with its own risks: [Images and SVGs](/docs/developer/stored-files), [PDFs](/docs/developer/stored-files), [Audio](/docs/developer/stored-files), [Video](/docs/developer/stored-files), [Captions and Transcripts](/docs/developer/stored-files) and [Embeds](/docs/developer/embeds).

## What can go wrong

| Risk | What the app does |
| --- | --- |
| A crafted file takes over the program that decodes it | The upload is opened only by the cleaning job. With the [Hot Cell](/docs/developer/hot-cell) on, that happens in a container with no network, no secrets and no access to the app's data |
| A file says it is a picture and is something else | The type is read from the bytes. The name and the type the browser claims decide nothing about what is kept |
| A photo gives away where it was taken, or who took it | Readers get a new file without that data. The details are kept encrypted, for the owner alone, until the owner shows one |
| A file runs a script in a reader's browser | Readers never get the upload. Every stored byte is sent with a policy that runs no script, under a neutral name |
| Someone passes on a link to a file | The link alone opens nothing. Each request needs a signed-in user, and asks the record that holds the file whether they may see it |
| Someone reads the storage or a backup | Uploads and originals are encrypted, each bound to its own record. [Some things are not](#what-is-not-protected) |
| A huge or slow file blocks everyone else | Size, pixel, length and time limits, one queue for each kind of work, and a limit on how many each person can have waiting |
| One person floods the app with uploads | 20 new files every 3 minutes for each person, shared by every way in |

## Where trust changes hands

```text
browser ──upload──▶ app ──sealed──▶ storage
                     │
                     ▼ the job opens the seal
                  Hot Cell ──clean copy──▶ app checks it ──▶ storage
                                                              │
reader ◀──signed in, allowed by the holder, sandboxed────────┘
```

1. **The browser to the app.** Nothing the browser says is trusted: not the name, the type or the size. The size is counted and the type is read again from the bytes.
2. **The app to storage.** The upload is encrypted first. Storage, and any backup of it, holds bytes it can't read.
3. **The job to the cleaner.** Only the job opens an upload. With the Hot Cell on, libvips, `exiftool`, `qpdf` and ffmpeg run there and not in the app.
4. **The cleaner back to the app.** The result is not trusted either. The app checks that nothing is left that should be gone, and refuses the file if it is.
5. **Storage to the reader.** The holder decides on every request. Nothing is cached where another person could get it.

## Without the Hot Cell

The app works with the cell off, and does less to protect you:

- **Images and PDFs** are opened inside the app's own processes, which hold its keys and its data. A flaw in a decoder could reach both.
- **An SVG** is drawn in a separate process with a deadline. That process is not a sandbox.
- **Sound and video** are refused in production. The app never decodes them there itself.

Everything else on this page works the same either way. [Set Up Files and Media](/docs/developer/stored-files) helps you decide.

## What is not protected

- **The clean copies are not encrypted in storage.** Neither are the small cropped avatars and logos.
- **Working copies exist on the server's disk while a file is cleaned.** They are temporary files that only the app's user can read. They are not in storage or in backups.
- **Nothing scans for viruses.** Readers get a rebuilt copy, but the owner can download their own original exactly as they sent it.
- **What a picture shows is not checked.** A face, a street sign or a document in view stays in view. So does speech in a recording.
- **Flashing is not checked.** An animation or a video can flash fast enough to cause a seizure.
- **An embedded player belongs to another site.** Once a reader opens it, that site learns their address. See [Embeds](/docs/developer/embeds#the-player).
- **A lost encryption key can't be undone.** Originals sealed under it can't be opened again. See [Sealed originals](#sealed-originals).

## Rules for your own code

Tests fail a change that breaks the first three.

- **Store an upload through `StoredFile`**, with `create_sealed!`, or the methods `holds_file` and `holds_files` give your model. Never attach raw bytes. `spec/code_smells/uploads_are_sealed_spec.rb` checks.
- **Never decode an upload yourself.** `spec/code_smells/uploads_decode_only_in_stored_file_spec.rb` checks.
- **Send stored bytes only through the helpers in `StoredFilesController`**, which add the sandbox headers. `spec/requests/stored_files/serving_headers_spec.rb` checks.
- **Answer `stored_file_visible_to?` on every model that holds files.** The default shows a file to the person who uploaded it and nobody else.
- **Find the holder through the workspace**, never with `Model.find(params[:id])`.

## Sealed originals

`StoredFile::Original` (`app/models/stored_file/original.rb`) encrypts an original's bytes and decrypts them again. Every upload is sealed with it before it is stored, [processing](/docs/developer/stored-files) opens it to clean it, and [Serving](#serving) opens the original for its download.

- **Cipher.** AES-256-GCM. Each encryption uses a fresh random 12-byte nonce, and the sealed bytes are the nonce, then the 16-byte authentication tag, then the ciphertext.
- **Key.** Derived from the app's Active Record encryption primary key, using the label `stored file originals`. The derived key is separate from anything Active Record encrypts itself.
- **Bound to its record.** The stored file's id is authenticated along with the bytes, so an original opens only under the record it was sealed for. Opening it under another id, or after any byte changed, raises `StoredFile::Original::Unreadable`.
- **In pieces.** `Original.encrypt_file(path, stored_file_id:)` and `Original.decrypt_file(io, stored_file_id:)` do the same work a megabyte at a time (`CHUNK_BYTES`), so a 100 MB recording never sits whole in memory: sealing and opening a 120 MB file grows the process by about 4 MB, measured in `spec/models/stored_file/original_spec.rb` with the garbage collector off, so a piece left behind for it counts as held. Each returns a new `Tempfile`, rewound, which the caller closes with `close!`. `decrypt_file` unlinks its file the moment it is made and keeps only the open descriptor, so a decrypted original, up to 500 MB of video, never has a name on disk, even while it is being written or if the worker is killed; `spec/models/stored_file/original_spec.rb` checks for a named file at every piece it reads. That anonymity is `decrypt_file`'s own file only: a copy streams those bytes straight into processing's working copy, a named temporary file with mode 0600 like every upload's (`Tempfile.create("stored_file")`), and the video cleaner makes another, because ffmpeg and exiftool are handed a path (or, in the cell, a descriptor of that file). So a copy's plaintext does have a name on disk while it is processed. The layout is the same as `encrypt`'s, so a file sealed one way opens the other. The tag is known only once every piece has gone through, so `encrypt_file` writes the nonce and 16 placeholder bytes, then the ciphertext, then seeks back and writes the tag over the placeholder. `decrypt_file` reads the nonce and tag first, rewinding `io` for each key it tries, and hands back its temporary file only after the tag has checked every piece; on a failed check the partly written file is deleted and `Unreadable` is raised, as `decrypt` does. Both write with `syswrite`, unbuffered: measured on a 120 MB file, `IO#write` grew the process by about 60 MB and `syswrite` by about 1 MB. `encrypt` and `decrypt` stay, and the original's download route (`StoredFiles::OriginalsController`) still opens the whole original with `decrypt`.
- **Rotation.** The newest primary key encrypts. Every key the app still holds is tried, newest first, to decrypt, so adding a new primary key keeps older originals readable. An original sealed under a key the app no longer holds cannot be read.
- **Finding a lost key.** `StoredFile::Original.unreadable_count` counts files with an upload or original sealed under a key the app no longer holds, and `original_key_fingerprint` is indexed for it. `bin/rails stored_files:check_keys` refuses while it is above zero, and lists each file with its state. `bin/rails deploy:check` refuses too in production, and warns anywhere else ([Changing the primary key](deployment#what-production-credentials-hold)). `/up` counts once per process and logs the problem as an error; it answers 503, with no reason, only when `unreadable_originals_fail_health_check` is `true` in `config/stored_files.yml`. That setting ships `false`, and a fork's file without it reads as off.
- **Sealed on arrival.** `StoredFile.create_sealed!(io, **attributes)` and `#seal_upload!(io)` (`app/models/stored_file/sealing.rb`) encrypt an upload before Active Storage sees it. A save that changes `upload` is refused unless the same save writes a new `original_key_fingerprint`, as the sealer does, and the type and size are a sealed upload's. Code that skips validation still gets a raw file past: `save(validate: false)`, `update_attribute`, or `upload_blob=`. So does code that writes the fingerprint itself. Every way in uses them: the editor, a file slot, avatar and logo originals, posters, covers and re-homing. The row is made first, because the seal is bound to its id, and the bytes are stored once the outermost transaction commits, so a save that rolls back stores nothing. If storage refuses the bytes at that point, `create_sealed!` removes the row it made and the error is raised; the rest of the transaction stays committed, and an earlier file in the slot stays in place. If sealing fails, the upload fails: nothing falls back to storing raw bytes. `original_key_fingerprint` is written with the seal and cleared when the sealed bytes are purged.
- **What isn't encrypted.**
  - The temporary files a large request and the job use on the server. They are not in storage or in backups.
  - Uploads stored raw by an earlier version, until their job cleans them, and any copy of one in an older backup.
  - The small cropped `avatar` and `logo`, which everyone sees, and the cleaned `file` with its sized copies.
  - Files your own code attaches without `StoredFile`, and files from before stored files until they are [re-homed](/docs/developer/stored-files).
- **Configuration.** With no Active Record encryption primary key configured, sealing raises Active Record's own configuration error rather than falling back to anything.

## The record and who may see a file

Each uploaded file is one `StoredFile` row (the `stored_files` table). It is not workspace-scoped and not audited, because an avatar belongs to no workspace and its details must never reach the activity log.

- **Where it lives.** `workspace_id` is optional. `holder_type` and `holder_id` name the record holding the file, and are both set or both empty (a database check). `uploader_id` is set for every upload, and a user who uploaded a file cannot be deleted while it exists. It is empty only for a file [re-homed from before stored files](/docs/developer/stored-files), whose uploader nobody recorded. A file with no uploader gives its original to nobody (`original_for?` is false for everyone, no one signed in included), its preview to nobody (`StoredFilePolicy#preview?`), and lets nobody show or hide a detail; who sees the cleaned file is still its holder's call.
- **What it is.** `kind` is `image`, `pdf`, `audio`, `video` or `caption` (the database check `stored_files_kind_known`). Every kind is processed: a recording of sound is cleaned into a fresh M4A (see [Audio cleaning](/docs/developer/stored-files)), and a video, once the app turns video on, into a fresh MP4 (see [Video cleaning](/docs/developer/stored-files)). A caption is written again as WebVTT (see [Captions](/docs/developer/stored-files)). A slot that takes video takes it through the slot route ([One file in a slot](/docs/developer/stored-files)). `state` is `waiting`, `processing`, `ready` or `failed`, and `failure` is a column for the refusal key. `revision` is an integer, zero to start.
- **What it keeps.** `details` (extracted metadata) and `description` are encrypted at rest. `shown_details` and `edits` are JSON. `width` and `height` are integer columns.
- **Its bytes.** Three attachments: `upload` (the upload, sealed, until the file is ready), `file` (the cleaned copy) and `original` (the sealed original). No blob backs two stored files; a partial unique index on `active_storage_attachments` enforces it. `file` is held to `StoredFiles.largest_size`, the largest `size` in `config/stored_files.yml` of a file type that is not `enabled: false` (100 MB in the base, audio's size, since video is off). `upload` and `original` are held to that plus `StoredFile::SEALING_ROOM` (1 KB) for the nonce and tag the sealer adds. `upload` is checked only when it changes, so a row that still holds a raw upload from an earlier version can be saved and processed.

A model holding stored files includes `HoldsFiles`, directly or through `WritesRichTextFiles`, which includes it. `HoldsFiles` gives it `has_many :stored_files` (destroyed with it) and the seams a fork overrides. Each default asks the holder's own records, never `Current.workspace`.

- `stored_file_owner(stored_file)` is the uploader. A document's card shows the Details link only when the file's uploader is the reader, so a holder that overrides `stored_file_owner` must change that check too: `StoredFile#details_link_for?(user)`, which makes the uploader check before it asks the policy.
- `stored_file_visible_to?(user, stored_file)` is the owner alone, unless the holder answers otherwise.
- `stored_file_original_for?(user, stored_file)` is the owner alone. It isn't asked once the original is [removed](/docs/developer/stored-files): then nobody gets it.
- `stored_file_copyable_by?(user, stored_file)` is false: whether someone who sees the file may copy it into other writing. `WritesRichTextFiles` answers true for a file in its own text, whoever asks. See [Who may copy a file](/docs/developer/stored-files).
- `stored_file_limits` is `{}`: a holder's own lower limits.
- `workspace_file_limits_apply?` is false: whether the workspace's own file limits govern the holder's files (see the Limits bullet under [Processing](/docs/developer/stored-files)). `WritesRichTextFiles` answers true.
- `stored_file_cropped?(stored_file)` is false: whether everyone sees the file cut to its owner's crop. `User` and `Workspace` answer true, for avatars and logos.

The four holders in the base:

- **`User`:** an avatar's original is visible to that user alone.
- **`Workspace`:** a logo file is visible to that workspace's current members, while the workspace is neither deleted nor suspended (`Workspace#opens_for?`), so any admin can re-crop from its cleaned copy. That closes for everyone, its uploader included, while the workspace is suspended or once it is deleted. The original stays with its uploader, the admin who saved it, even after they leave the workspace, since it holds their own bytes. See [Workspace logo originals](/docs/developer/stored-files).
- **`Project`:** a logo is visible to the current members of the project's workspace, not only the project's own members, because the workspace's project list draws every project's logo. It closes once the project or its workspace is deleted, or while the workspace is suspended (`Workspace#opens_for?`); an archived project still shows it. A client sees it while their access reaches the project and its client area is on. `Project#upload_logo!(io, by:)` makes a new logo. It first reads what the bytes are (never the name) and raises `Project::NotAnImage` for anything outside `ApplicationRecord::IMAGE_CONTENT_TYPES`, a PDF or SVG included, before anything changes. Then it creates a `processing` stored file the project holds, uploaded by `by`, its upload sealed, with `StoredFile::ProcessJob` enqueued at its revision once that commits. Only when the new file is stored does it destroy the logo file the project held, so a storage error leaves the earlier logo as it was. A logo over its holder's limit (`limit_for(:size)`, 5 MB) raises `Project::LogoTooLarge` before anything is stored or the old logo destroyed, so the earlier logo stays. One the job refuses later for another reason has already replaced it: the earlier stored logo is gone, so only a logo attached before stored files (if the project has one) or the project's initials remain. `Project#logo_file` is the newest one it holds, whatever its state. `Project#stored_file_limits` is `{ image: { size: 5.megabytes } }`, so `limit_for(:size)` holds a logo to 5 MB. A reader is served the cleaned `file` (or a sized copy of it) through `/files` (see [Serving](#serving)), never the upload or the original. A project's logo is drawn uncropped: `Project` does not answer `stored_file_cropped?`, so it keeps the default `false` and readers get the whole cleaned image, which the round avatar fills with `object-cover`. The projects list and a project's page draw the logo through `project_logo_src` in `Workspaces::ProjectsController`: a `ready` `logo_file` is drawn from `/files/<signed id>?size=320`, the smallest sized copy, since the largest avatar there is 64px. Until it is ready (`waiting`, `processing` or `failed`), a logo attached before stored files (`Project#logo`, Active Storage) keeps showing; with neither, the page shows the project's initials, never a broken image or the upload. A ready `logo_file` wins over an older logo, which stays attached until a later change moves it. The list preloads `stored_files` and `logo_attachment: :blob`, one query each for every row. `project_logo_src` moves to a helper once a project's logo is drawn outside this controller.
  - **Not done yet.** Nothing in the app uploads a project logo: `upload_logo!` has no caller, and no form has a logo field. Logos attached before stored files move onto stored files in a later change. An uploader gets no message when the job later refuses their logo; the project just shows its fallback.
- **`Document`:** a figure is visible to a member of the document's project, or to a client of a project whose client area is on, when the document's resource is shown to clients.

A document member's answer follows the same gates as the document page: no once the document, its project or its workspace is deleted, while the workspace is suspended, or while the project's docs tool is off (`Project#tool_enabled?(:docs)`, the check the document page redirects on). A client's answer follows the client area's document page, which does not check the docs tool, so a client still sees a shared document's figures while it is off. An archived project or workspace still opens that page, so its figures still show.

An unclaimed file, with no holder yet, is visible to its uploader alone.

## Serving

`StoredFilesController` serves a stored file at `GET /files/:id`, and `StoredFiles::OriginalsController` serves its original at `GET /files/:id/original`. The `:id` is the file's signed id for the purpose `:stored_file`: `stored_file_path(file.signed_id(purpose: :stored_file), size: 1280)`, the address a document's figure draws its `src` from.

- **Signed in, and ready.** The routes need a signed-in user. Only a `ready` file is served; a file in any other state is not found, even when bytes are already attached to it.
- **Who may see it.** `StoredFilePolicy#show?` asks `visible_to?`, and so the holder (see [The record and who may see a file](#the-record-and-who-may-see-a-file)). A signed-in user the holder does not let see it gets not found, never a redirect. A request spec covers a member of another workspace for each of the four holders, and a client with and without access to a document.
- **Every answer.** `Cache-Control: private, no-store` and `X-Content-Type-Options: nosniff`, on refusals too. The file goes out under a neutral name, `file.jpg`, `file.png`, `file.pdf`, `file.m4a` or `file.mp4`, never its uploaded one; an original downloads as `original.` and the extension of its type (`StoredFilesController::EXTENSIONS` lists every type a stored file takes, and a spec fails on one with no extension, so it is never `.bin`). An image is sent inline; a PDF is sent as an attachment, so the browser downloads it rather than opening it in the app's origin.
- **Every stored byte is sandboxed.** Whatever it is, wherever it is sent from (the served file, its original, the uploader's preview), the bytes carry `Content-Security-Policy: sandbox; default-src 'none'; img-src data:; style-src 'unsafe-inline'` (`sandbox` runs no script and gives the bytes an opaque origin, `default-src 'none'` fetches nothing, so an SVG opened on its own cannot leak the viewer's address, and `img-src` and `style-src` leave an SVG its own embedded images and styles), `X-Content-Type-Options: nosniff` and a `Content-Disposition` (inline or attachment, never absent). Two places set them: `keep_private` sets `nosniff` and `Cache-Control` on every answer, and `send_bytes`, `send_blob` and `send_tempfile` (through `set_file_headers`) set the sandbox and the disposition on every answer that carries bytes. Send stored bytes only through `send_bytes`, `send_blob` or `send_tempfile`, which share the same headers. An SVG that reaches a browser, however its type was declared, runs no script. `spec/requests/stored_files/serving_headers_spec.rb` lists every route whose controller is under `stored_files/` or inherits `StoredFilesController`, gives each action a path and an expected outcome (sends bytes, or refuses an SVG), and fails on an action it has not classified, so a new serving action must be classified there before the suite passes. `original_content_type` is read from the bytes by `StoredFile::Processing` (never the client's claim), so a variant such as `image/svg+xml; charset=utf-8` is not stored by the app; the guard tries those values anyway.
- **Byte ranges.** `Accept-Ranges: bytes`. One range is answered with 206 and that range's bytes (`download_chunk`); several, or none, get the whole file with 200; a range past the end gets 416. A whole file, and every range (one covering the whole file, as a player's `bytes=0-` does, included), is read from storage a piece at a time (`StoredFilesController::CHUNK_BYTES`, 1 MiB for a range, the service's own pieces for a whole file) and sent as it is read, so no file or range is ever one String and none is copied to disk. A storage error after the headers have gone cuts the connection short of its `Content-Length`. The whole-file and original answers carry no ETag (the body is not buffered to make one). The body is written by hand, not through `ActiveStorage::Streaming`, which would send the stored name and turn on `ActionController::Live`.
- **Sizes only.** `?size=` takes one of `StoredFile::SIZES` and serves the sized copy [processing](/docs/developer/stored-files) made. Any other width, a size of a PDF (which has no sized copies), or a copy that no longer exists, is not found. Nothing is transformed on request.
- **The animation.** `?animation=` serves an animated image's [moving copy](/docs/developer/stored-files), as `file.webp`. A file without one is not found.
- **The original.** `StoredFilePolicy#original?` asks `original_for?`, which for a [re-homed](/docs/developer/stored-files) file also asks `visible_to?`, because its uploader is the one its holder named. The route is rate-limited per user, 20 downloads in 3 minutes (scope `stored_file_originals`, in `Rails.cache`), because each request decrypts the original to temporary disk, up to a second copy of a large file, before its first byte goes out; past it the answer is a plain 429 (`stored_files.originals.rate_limited`) with no bytes. The original is opened by `StoredFile#opened_original` (also what a copy reads): `Blob#open` fetches it to a temporary file, checking its checksum, and `Original.decrypt_file` opens it piece by piece into another, so it is never one String. The tag is checked before a byte is sent. `decrypt_file` hands back a file already unlinked, keeping only its open descriptor, so the decrypted original never has a name on disk and a killed worker leaves nothing. It is always sent as an attachment named `original` with the extension of `original_content_type` (`original.bin` when unknown), in that type. An original that does not open, or whose stored bytes no longer match their checksum, is not found, with a warning in the log. `spec/requests/stored_files_memory_spec.rb` proves the memory claim: a 120 MB recording goes through `process` and the original's download while a second thread, collecting first, samples the String bytes alive, which stay under a quarter of the file. Resident size is no measure: Active Storage reads in 5 MB Strings that the allocator keeps, so a run with the collector off or a plain `ps` shows the whole file passing through (the original's copy into storage included).
- **Preview while waiting.** `StoredFiles::PreviewsController` opens the sealed upload and serves its bytes at `GET /files/:id/preview` (same signed id) so the editor can draw an image before its document is saved. `StoredFilePolicy#preview?` is true for the uploader alone (anyone else, a workspace-mate included, gets not found), and for a re-homed file only while its holder lets them see it, and the upload is served only while the file is `waiting` or `processing`: a `ready` file redirects its uploader to `/files/:id`, and a `failed` file, or an upload that is missing or does not open, is not found. The type is sniffed from the bytes, never the declared type, and must be an image in `ApplicationRecord::IMAGE_CONTENT_TYPES` other than SVG, else not found. The answer carries `Cache-Control: private, no-store`, `X-Content-Type-Options: nosniff`, the same sandbox policy and an inline `file.<ext>` name. These are the uploader's own unprocessed bytes, GPS included, and no reader ever gets them.

### Active Storage's stock routes

`RefusesStoredFileBlobs`, included by `config/initializers/stored_file_blobs.rb` into the stock blob and representation controllers (redirect and proxy), answers not found:

- for a blob attached to a `StoredFile` (`file`, `original` or `upload`), for any representation of it, and for a variant's own blob made from one. It refuses before the stock controller processes a variant, so a refused request never makes one.
- for an image a rich text embeds as a bare blob, from before stored files, and for a variant's own blob made from one: on both blob routes, and on the representation proxy route for any variation, stripping or not. These can still carry GPS until they are re-homed. The stock proxy controller marks every answer cacheable publicly forever, and the base app never links a proxy route.

A representation of such an image is served only through the representation redirect route, and only when its variation strips metadata (`saver: { strip: true }`), and under the neutral name `file` with the variant's extension. `RichTextImage.path` (`app/models/rich_text_image.rb`) builds that address, named `file` with the image's extension. `app/views/active_storage/blobs/_blob.html.erb` draws images from it and shows no file name (a writer's own caption stays). A file it does not draw as an image is labelled by kind and size, such as `PDF, 1.2 MB`. `config/initializers/action_text_rendering.rb` keeps the `url` and `filename` attributes out of the rich text readers see. The editor still receives both, with an image's `url` replaced in the editor's HTML by `RichTextImage.path`, or by [an address your app chooses](/docs/developer/rich-text-images#the-address-the-editor-uses-for-older-images). Showing the edit page writes nothing. Lexxy saves the `url` its image was drawn from, though, so once a writer saves the document, the stored body holds the stripping address instead of the raw one. `write` stores the stripping address even when the editor drew from your app's own.

A pre-stored-files image's stored `url` is therefore saved by the editor in one of two shapes, though re-homing recognizes any spelling a browser resolves to an Active Storage route carrying a signed blob id (see the `StoredFile.legacy_blob` bullet under [Files from before stored files](/docs/developer/stored-files)):

- the raw blob address it was uploaded with, `/rails/active_storage/blobs/redirect/<signed blob id>/<name>`, until the document is saved again from the editor;
- `RichTextImage.path`'s address after that, `/rails/active_storage/representations/redirect/<signed blob id>/<variation key>/file.<ext>`, whose variation is `resize_to_limit: [1024, 768]` with `saver: { strip: true }`.

Either way, the attachment's `sgid` names the blob.

A rich-text attachment that is not an image is refused the same way: see the "What a reader sees" bullet under [Files from before stored files](/docs/developer/stored-files).
