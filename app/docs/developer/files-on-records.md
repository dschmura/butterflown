---
title: Files on Your Own Records
description: How to let a model of your own hold one file in a named slot or an ordered set of files, with the form, the route, the checks, and what to call from an API or a job
keywords: holds_file holds_files slot set cover photo form upload route uploadstoslot arrangesset api job holder visible release order label limit
---

# Files on Your Own Records

A model can hold files without a document or an editor: a cover picture, a signed form, an album of photos. You declare what it holds, draw one route, and render a form.

## Choose one

| You want | Use |
| --- | --- |
| One file that a new one replaces | [`holds_file`](#one-file-in-a-slot) |
| Many files, in an order people choose | [`holds_files`](#a-set-of-files) |
| Files inside written text | [A rich-text field](/docs/developer/rich-text-images) |

Both take any of `image`, `pdf`, `audio` and `video`, and treat each kind as its own page describes.

## The risks

| Risk | What the app does | What you do |
| --- | --- | --- |
| Someone adds a file to a record they may not edit | The route asks your policy's `update?` | Write the policy |
| Someone reaches a record in another workspace | Nothing: only your code knows how to find it | Find the record through the workspace in `slot_holder` |
| The wrong people see a file | The uploader alone sees it by default | Answer `stored_file_visible_to?` |
| A file of the wrong kind | Refused from its bytes, before anything is stored | List only the kinds you need |

## From an API or a job

The app has no API for files. If you build one, follow [APIs, Webhooks and MCP](/docs/developer/machine-clients) for the workspace and the signed-in user, then call the method the form's route calls:

```ruby
listing = workspace.listings.find(id)
Pundit.authorize(user, listing, :update?)
listing.replace_recording!(upload: io, uploader: user)   # one file
listing.add_to_photos!(upload: io, uploader: user)       # a set
```

The model reads the kind from the bytes, seals the upload and starts the job. It does **not** do what the route does first, so do these yourself:

- **The size.** The model stores a file up to the app's largest size for any kind. The job refuses one over its own limit later.
- **The room.** Ask `workspace.storage_room_for?(io.size)`, which answers for the workspace's limit and the app's. The model stores the file either way.
- **The budget.** Count requests with `StoredFile::NewFileBudget`, as `ChecksUploads` does.
- **Whether its kind is on.** Ask `StoredFile::MediaTools.available?` before you take sound or video. A kind that is turned off is refused later, by the job.

Rescue `HoldsFiles::WrongKind` for the wrong kind of file, and `ActiveRecord::RecordInvalid` for a full set, an unknown label, or too many recordings waiting. `upload` is an open file or any IO. Tell the caller the file is `processing`: it is not ready when the call returns.

## One file in a slot

A holder can keep one file in a named slot: a recording, a cover picture, a signed form. Three columns on `stored_files` say where a file sits in its holder: `slot` (a string, such as `"recording"`), and `position` and `label`, which only [a set of files](#a-set-of-files) uses. A file gets its slot only from `replace_<slot>!`, or from a set's `add_to_<slot>!`: `claim!` refuses a slotted file and `copy_for` gives none.

```ruby
class Listing < ApplicationRecord
  include HoldsFiles

  holds_file :recording, kinds: %i[audio video]
end
```

`holds_file` gives the model three things, and the holder's other answers (who owns a file, who sees it) stay what they were:

- **`Listing.recording_kinds`** is `[:audio, :video]`, the kinds the slot takes.
- **`listing.replace_recording!(upload:, uploader:)`** reads what the bytes are (`StoredFile.content_type_of_bytes`, never the name or the browser's type). Bytes of a kind the slot does not take raise `HoldsFiles::WrongKind`, and nothing is stored. Otherwise it creates a `processing` stored file in the slot, held by the listing, uploaded by `uploader`, in the listing's `workspace` when it has one, and enqueues `StoredFile::ProcessJob`. Its upload is sealed before it is stored and marked analyzed, so no analyzer (libvips, ffprobe) opens the bytes in the caller's process: the job is the first to decode them. It answers that file. Its size is not checked here: a file within `StoredFiles.largest_size` (100 MB in the base) but over its kind's limit is stored, the job refuses it `too_large`, and the earlier ready file stays shown. The caller decides who may replace it, as for every holding verb.
- **`listing.recording_file`** is the newest `ready` file in the slot, or, when none is ready, the newest file there (`processing` or `failed`), or nil. A replacement still processing never hides the file shown.

**Replaced only once the new file is ready.** The earlier file is not touched when a replacement arrives. When the job makes the new file `ready`, the same transaction releases every earlier file the holder has in that slot, with their children. A replacement the job refuses leaves the earlier file as it was. Of two replacements, the later one wins whichever is ready first: a file releases only files older than itself, so the earlier one, finishing second, releases nothing and is itself released when the later one is ready. Only slots a holder declares with `holds_file` work this way (`holds_one_file_in?(slot)`); a file in any other slot is never released by a newer one.

**A file's children.** A caption, poster or cover picture belongs to its recording: `StoredFile#parent` names the recording, and `#children` are what belongs to it. Processing makes a video's poster this way ([The poster](/docs/developer/files-video#the-poster)). A child takes its parent's holder when it is made, and is refused (`ActiveRecord::RecordInvalid`) under any other holder, under a parent that is itself a child, as its own parent, or when it already has children of its own (a parent never becomes a child). No claim or copy gives it another holder. The holder answers for a child as it does for the parent: `owner`, `visible_to?` and `original_for?` pass the parent to `stored_file_owner`, `stored_file_visible_to?` and `stored_file_original_for?`, so whoever sees the recording sees its caption, and no holder answers a new question. Releasing a parent releases its children. Remove a parent with `destroy` (`release!`, or the holder's own `destroy`), never `delete_all`: `parent_id`'s foreign key restricts, so a delete that skips the callbacks fails while the parent has children. A slot's file is never a child, and a child is never released by its slot.

- **In a rich-text holder.** A holder that writes rich text and also declares `holds_file` keeps its slot's file and every child on each write: `WritesRichTextFiles#write` releases only unslotted files with no parent that the field no longer names, even when the holder answers `stored_file_in_rich_text?` true for every file, as `Document` does.
- **Proven on a test-only holder.** `TestHolder` (`spec/support/test_holders.rb`) has a recording slot and a picture slot. Its table is made only in the test database, before the suite, so `db/schema.rb` never has it.
- **The upload route.** One route fills any holder's slot: `POST <holder's path>/slots/:slot` with a `file` field. A holder's controller includes `UploadsToSlot` (`app/controllers/concerns/uploads_to_slot.rb`) and defines `slot_holder`, which finds the record through the request's workspace (never `Model.find(params[:id])`), so a record from another workspace is not found. Draw the route with the `holds_files` concern in `config/routes.rb`: `resources(:projects, only: []) { concerns :holds_files, controller: "projects/slot_uploads" }` gives `project_slot_upload_path(project, slot: "cover")`. The test-only `TestHolderSlotUploadsController` in `spec/support/test_holders.rb` is a complete example.
  - **What the including controller provides.** It inherits `ApplicationController`, which supplies Pundit's `authorize` and the rescue of `Pundit::NotAuthorizedError`, and `Current.user`, the uploader. Beyond `slot_holder`, the holder needs a policy whose `update?` says who may fill its slots. `redirect_to_referer` (back to the referer when it is on this site, else the root) is a private method the controller may override to send people elsewhere.
  - **Who.** `authorize holder, :update?`: whoever may edit the record may fill its slots, by the holder's own policy. Nothing is stored for anyone else, and the refusal is the app's own ("not authorized" flash). A slot the holder does not declare with `holds_file` or `holds_files` answers 404.
  - **What is refused, before anything is stored.** Each refusal redirects back with a flash (303) and creates no stored file and no blob. In this order: a `file` that is not an uploaded file, or bytes of a kind the slot does not take (`direct_uploads.type_not_allowed`; only the types in `StoredFile::UPLOAD_CONTENT_TYPES` are taken, so captions are refused whatever the slot declares, and a video is taken once `video.enabled` is on and then queued on `stored_files_video`; the kind is the sniffed bytes, never the declared type or name); audio or video while `StoredFile::MediaTools.available?` is false (`StoredFiles.media_unavailable_sentence`: "Recordings can't be added right now." or "Videos can't be added right now."); a file type that is off, whether the workspace turned it off (when the holder answers `workspace_file_limits_apply?` true) or the app did (`video` has `enabled: false` in `config/stored_files.yml`), naming it (`StoredFiles.turned_off_sentence`, which gives audio and video "is turned off"); a file larger than the lower of the app's, the workspace's and the holder's own `stored_file_limits` size for its kind, and for an SVG also the `svg` size (`direct_uploads.too_large`); a file the workspace, or the app, has no room for (`stored_files.storage_full`), a replacement included, since the earlier file is kept until the new one is ready. Last, at the insert itself, a video from an uploader who already has two videos waiting or processing, in any workspace (`stored_files.videos_waiting`; see [Sizing the video queue](/docs/developer/files-video#the-waiting-cap)): it rolls back, storing nothing. The size is the upload's own, as the request carries it; the job still counts the bytes it stores.
  - **How it stores.** It calls `replace_<slot>!(upload:, uploader: Current.user)` and nothing else: the model sniffs again, seals the upload and enqueues the job. The route decodes nothing; it asks only what type the bytes are and how large the file is.
  - **Budget.** `rate_limit` counts each request in `StoredFile::NewFileBudget::SCOPE` per user, 20 every 3 minutes, so slot uploads and the editor's share one budget. Past it the user is sent back with `direct_uploads.rate_limited`.
  - **The form.** `stored_files/_slot_field` renders one labelled file input and an upload button that post to the route: `render "stored_files/slot_field", url: project_slot_upload_path(project, slot: "cover"), label: t(".cover"), accept: "image/*"` (`accept` is optional and only a hint to the browser; the route decides). The partial takes strict locals `url:`, `label:`, `accept:`, `id:` and `labels:` (a set's labels and their names, drawn as a list to pick from). The input's id comes from the url, so two slots on one page never collide, even with the same label or a label with no Latin letters; pass `id:` to name it. The button reads "Upload" with the label after it for screen readers.
  - **The holder's page shows what happened.** A successful upload sets no notice: the file is `processing` until the job finishes. The page that holds the form must draw the slot's file in its state (`<slot>_file`, and its `state`: `processing`, `ready` or `failed`), or the person sees nothing change.
- **What it does not do yet.** `copy_for` copies no child but a video's captions, and the copy itself has no parent. A 3GP recording sniffs as `video/quicktime`, so it is a `video` file: refused as turned off while the app has video off, and cleaned as a video once it is on.
- **Older one-file holders.** A user's avatar original, a workspace's logo original and a project's logo predate `holds_file` and still release the earlier file as the new one arrives ([Avatar originals](/docs/developer/files-images#avatar-originals), [Workspace logo originals](/docs/developer/files-images#workspace-logo-originals), the `Project` bullet under [The record and who may see a file](/docs/developer/files-security#the-record-and-who-may-see-a-file)). They could adopt `holds_file` later.

## A set of files

A holder can also keep many files in a named slot, in an order the people who edit it choose: photos of an object, the pages of a letter. Nothing in the base app does yet; it is proven on the test-only `TestHolder` (`spec/support/test_holders.rb`).

```ruby
class Listing < ApplicationRecord
  include HoldsFiles

  holds_files :photos, kinds: %i[image], labels: %w[front back], limit: 12
end
```

`labels:` and `limit:` are optional. Without `labels:` a file's label is any text, and without `limit:` there is no most. A slot is declared once, as a set or for one file; a second declaration raises `ArgumentError`. `holds_files` gives the model:

- **`Listing.photos_kinds`** is `[:image]`, the kinds the set takes.
- **`listing.photos_files`** is every file in the set, in its order and whatever its state. A page for readers draws the `ready` ones (`photos_files.where(state: "ready")`) and, as anywhere, asks `visible_to?` of each.
- **`listing.add_to_photos!(upload:, uploader:, label: nil)`** adds one file at the end. It reads the kind from the bytes, seals the upload and enqueues the job as `replace_<slot>!` does, and raises `HoldsFiles::WrongKind` the same way. A file past the limit, or a label the set does not list, raises `ActiveRecord::RecordInvalid` and stores nothing. Files still processing and files that failed count towards the limit, since each is in the set until it is removed.

Each file then has its own verbs, and the caller decides who may use them:

- **`stored_file.move_to!(place)`** moves it to a place counted from 0 and moves the others along. A place past either end is that end. A file in no set raises `StoredFile::InSet::NotInSet`.
- **`stored_file.update!(label: "back")`** changes its label, held to the set's list. A label you later drop from the list stays on the files that have it.
- **`stored_file.release!`** removes it, with its children. The others keep their order.

`position` says only which file comes first, so removing one leaves a gap in the numbers. Show a place from the list's own order, never from `position`. An upload reads the count and takes the last place inside its own write, so two at once never share a place or pass the limit.

### The set's routes and page

One controller serves every set a record holds. It includes `ArrangesSet` (`app/controllers/concerns/arranges_set.rb`), which brings `UploadsToSlot` with it, and defines `slot_holder` in the same way. Draw its routes with the `holds_file_sets` concern, in place of `holds_files`: `resources(:listings, only: []) { concerns :holds_file_sets, controller: "listing_files" }`.

| Request | What it does |
| --- | --- |
| `POST …/slots/photos` with `file` and an optional `label` | Adds one file, with the checks and budget of [the upload route](#one-file-in-a-slot) |
| `PATCH …/slots/photos/files/:id` with `position` | Moves it, and says its new place in the notice |
| `PATCH …/slots/photos/files/:id` with `label` | Labels it; an empty label clears it |
| `DELETE …/slots/photos/files/:id` | Removes it |

Every one asks `authorize holder, :update?`: whoever may edit the record may arrange its files, whoever uploaded them. A file of another record, or a slot that is no set, answers 404. A `position` that is no whole number answers 400.

`stored_files/_set` draws the set for the people who may edit it: a list with each file's picture, state, label, "Move up", "Move down" and "Remove", then the form that adds one, or a sentence when the set is full. Every button works by keyboard, and focus stays in the set after each change.

```erb
<%= render "stored_files/set", holder: @listing, slot: "photos", label: t(".photos"), accept: "image/*",
      upload_url: listing_slot_upload_path(@listing, slot: "photos"),
      file_url: ->(stored_file) { listing_slot_file_path(@listing, slot: "photos", id: stored_file.id) } %>
```

- **Who sees the pictures.** The list shows a picture only to someone its holder lets see the file, and by default that is its uploader alone. Answer `stored_file_visible_to?` on your model, or other editors see "File 2" with no picture.
- **Names.** A file is named by its description, or "File 2" without one.
- **Label names.** A label is stored as you declare it and shown through `human_attribute_name`, so translate it at `activerecord.attributes.listing/photos_labels.front`.

## Holding

`StoredFile::Holding` gives a stored file four verbs. Each is safe on its own, and in each the caller, the holder's write, decides who may use it: these methods check the file's state, never the user.

- **`claim!(holder:)`.** A `waiting` file nobody holds, with no slot and no parent, becomes the holder's and `processing` in one guarded `UPDATE ... WHERE holder_id IS NULL AND state = 'waiting'`, so two saves cannot both claim it. `StoredFile::ProcessJob` is enqueued with the resulting revision once the surrounding transaction commits, so a rolled-back save enqueues nothing. The job pins `enqueue_after_transaction_commit`, so this holds on any `load_defaults`. A file already held, not waiting, in a slot or with a parent raises `StoredFile::Holding::NotClaimable` and is left as it was: a claim would skip a slot's kinds, or put a child under a holder its parent does not have.
- **`release!`.** The file is held by nothing now, so its row is destroyed. Active Storage purges its blobs afterwards, in its own `purge_later` jobs.
- **`remove_original!`.** The cleaned file stays and its original goes. See [Removing only the original](#removing-only-the-original).
- **`copy_for(holder:, workspace:, by:)`.** A new `processing` stored file for another holder, with the same uploader, kind, details, edits and description, and none of its details shown: the owner chose which to show for the source's readers, not for the copy's. A recording's [transcript](/docs/developer/files-captions#transcripts) and a video's `ready` [captions](/docs/developer/files-captions#captions) are copied with it. It has no slot, position, label or parent, which belong to the source's holder, so a copy never replaces the new holder's slot file. It names this file as `copied_from`, and the writer `by` as `copied_by`, whom the video cap counts (`by` is required, so a caller must name the writer; `write` always does; a video or recording copied with `by: nil` raises `ArgumentError`, creating nothing, so no such copy escapes the cap uncounted), and has no `upload`: `copy_for` reads no bytes, so a save holding the write lock never downloads or decrypts an original. The job then opens this file's original, cleans it, makes its sized copies and seals the original again under the copy's id, so it does not open under the source's. It raises `StoredFile::Holding::NotCopyable`, creating nothing, when the file is not `ready`, has no original, or `workspace` is not the file's own: a figure is never copied across workspaces. A file whose original was removed raises `StoredFile::Holding::OriginalRemoved`, a kind of `NotCopyable`. With no upload, the copy has no preview while it is `processing`, so an editor reopened in those seconds draws no image for that figure until it is ready.

### Removing only the original

`StoredFile#remove_original!` removes a file's original and answers the file. The cleaned `file`, its sized copies, its `details` and its `description` stay, and so does everything readers see. It asks nothing about the user: the caller authorizes, as for `release!`.

- **What goes.** The sealed `original`, or an `upload` a refusal kept or an earlier version left, with `original_content_type` and `original_key_fingerprint`. The file's poster and cover lose theirs too. `original_removed_at` records when; never show it to readers. Calling it again keeps that date and removes any bytes that arrived since, such as an uploaded poster's, or an original an older version kept while a deploy had both running.
- **A file still being prepared.** A `waiting` or `processing` file needs its bytes, so it keeps them until it is `ready` or `failed`, and they go then. The caller doesn't wait or call again. If a first cleaning is refused, the file is `failed` and has nothing left to be cleaned from.
- **A second cleaning that is refused.** The file goes back to `ready` with its earlier cleaned file, whether the original was removed before the refusal or after it, and the holder's page refreshes. A track pick that was refused stays in `edits`, though the file doesn't play it.
- **Afterwards.** `original_for?` answers no for everyone from the moment it is called, and the original's address answers not found. `reprocess!` and `pick_track!` raise `NotReprocessable`, and the details page offers no track pickers. The owner can still pick another frame for a video's poster, which is taken from the cleaned file; a poster or cover the app makes later keeps no original. An image someone uploads as the poster later is a new file and keeps its own.
- **Copies.** Putting the file into other writing is refused with [`:file_original_removed`](/docs/developer/files-in-documents#writing-a-document). A copy that is already finished is a file of its own and keeps its own original. A copy still being made fails as `original_removed`, and nothing of it is stored. Copies keep the first uploader, so `StoredFile.where(uploader: user)` finds a person's files and every copy of them: `StoredFile.where(uploader: user).find_each(&:remove_original!)` removes them all.
- **When the bytes go.** The rows change in the surrounding transaction, and a purge job for each blob is enqueued once it commits, so a rollback keeps the original. If the process dies before the job is enqueued, `UnattachedBlobsSweepJob`, which runs daily, purges blobs more than 2 days old that nothing attaches. Rails deletes a blob's row first and its file second. If storage refuses the delete, the encrypted file stays with no row pointing to it, and neither a retry nor the sweep finds it. A failed `ActiveStorage::PurgeJob` is the sign to look for.
- **What it doesn't reach.** Older backups of the storage disk. An `avatar_original` or `logo_original` attachment from before stored files, which is unencrypted and stays until [its stored file](/docs/developer/files-upgrading#avatar-and-logo-originals-from-before-stored-files) is `ready` or a new upload replaces it. A blob from before stored files: a [re-homed](/docs/developer/files-upgrading#files-from-before-stored-files) file that failed leaves its figure on the old blob, and `remove_original!` stops the file from being retried but leaves that blob, so remove the figure from the text too.
