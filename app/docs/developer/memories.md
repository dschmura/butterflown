---
title: Memories
description: How a memory and its resources are stored and posted — the one posting verb, what a new memory defaults to, and the rules the models enforce
keywords: linked memories follows from related memories MemoryLink follows_memory_id upstream downstream keep reflection as my own memory republish memory memories resource resources reflection photo perspective anonymous post visibility only_me specific_people community comment reflect tag rule content warning encrypted
---

# Memories

A memory is one thing a member remembers. Its content is one or more resources: a written reflection or a photo, each from a contributor. The memory's author owns it; a resource from anyone else is a perspective.

## Posting

`Workspace#post_memory(author:, resources:, **attrs)` is the one way a memory is created. It builds the memory and every resource, credits each resource to the author, and saves them in one transaction under the workspace's row lock. It returns the memory, persisted or carrying its errors, so a form can render them. Resources arrive as plain attribute hashes (`kind:`, `body:`, `photo:`, `content_warning:`), so a controller converts its permitted params with `to_h` first.

Every resource posted this way is the author's. A perspective, a resource from another member on someone else's memory, will arrive through its own verb on `Memory`, gated by the memory's `reflect_rule`; `post_memory` keeps its promise that everything in it is the author's.

A memory refuses to save when:

- it has no resources;
- its author isn't a current member of the community;
- the community is archived, deleted or suspended (`Workspace#accepts_new_memories?`, which `MemoryPolicy#create?` asks too);
- it is anonymous and the community has `anonymous_posting` off.

An anonymous memory still records its author, because admins can reveal one.

## What a new memory starts as

| Field | Default | Choices |
| --- | --- | --- |
| `visibility` | `only_me` | `only_me`, `specific_people`, `community` |
| `comment_rule`, `reflect_rule`, `tag_rule` | `viewers` | `viewers`, `author` |
| `visible_to_guests` | false | |
| `anonymous` | false | |
| `author_was_there` | true | |

The audience values avoid `private`, which would collide with Ruby's `Module#private` as an enum scope. Each choice is checked in the model and by a database constraint.

## Title, when and where

An author may give the whole memory a title, when it happened and where (`Memory::Described`). All three are optional and encrypted. They are apart from a photo's own when and where, which show only if its author ticks them.

- **When is as exact as the author knows:** a day, a month, a season or a year, perhaps only around then. `Memory::Moment` keeps it in the `happened` column as one short text in the Extended Date/Time Format: `1987-02-14`, `1987-02`, `1987-24` (winter), `1987`, with `~` for "around". So it can be put in order later, though not by the database, since the column is encrypted. A month or season with no year is refused; a year with the month left open keeps the year.
- **Who sees them.** They belong to no part, so hiding a part wouldn't hide them. `Memory.describe_for(viewer, memories)` gives them only to someone who sees every part the author made: once moderation hides the author's words, or the viewer hides them for themselves, the title goes too. Every page and the search read them through it, except a former member's own page and the admins' view of a flagged memory.
- **A content warning covers them**, on the card and on the page, as it covers the words.
- **Keeping a reflection** as your own memory never brings the original's.

## Resources

`MemoryResource` is named apart from the template's `Resource`, which belongs to exactly one project. A written reflection needs words and carries no image; a photo needs an image (the app's `IMAGE_CONTENT_TYPES`, under 20 MB) and may carry a caption in the same column. A content warning is a short label of 60 characters or fewer.

### Words

A written part's words are rich text: `has_rich_text :words, encrypted: true` in `WrittenWords`, which `MemoryResource::Words` and `Comment` share, so they live in `action_text_rich_texts`, encrypted at rest like every other personal column. A photo's caption stays plain, in the encrypted `body` column.

- **Lexxy's formats, through Action Text's own sanitizer.** Whatever the editor makes is stored as sent and sanitized when shown, as for any Action Text content, with the tags and attributes Lexxy adds to the allowed list. Links that could run script are dropped there; images from other sites are stopped by the content security policy; and Rails' `Referrer-Policy` tells another site only our domain, never the memory a reader came from.
- **Images, PDFs, audio and video, as [stored files](stored-files) the words hold.** `WrittenWords` includes `WritesRichTextFiles`, so each file is cleaned before anyone else sees it, its original is kept sealed, and the part or comment it is in answers for it. Hiding, withdrawing or flagging the words covers their files; deleting the words deletes them.
  - **Uploading.** Only through the community's own route (`Workspaces::WordUploadsController`, a `RichTextUploadsController`), for someone who may post or reflect there, with the template's types and the community's own limits (20 MB for an image, 50 MB for a PDF, 100 MB and 30 minutes for audio, 500 MB and 10 minutes for video). The editor says why it refused a file, as a document's does. Audio and video need the media cell in production; without it either is refused ([Hot Cell](hot-cell)). A length is only known once the file is read, so a recording that is too long is refused after the memory is saved, in its place on the page. Until the save the editor shows "Video", "Sound" or "PDF", since a file's own name is never kept.
  - **Files alone.** A written part may hold files and no text. Wherever its opening words would be quoted, `words_excerpt` says what it holds instead ("A video, 2 recordings").
  - **Saving.** Words are saved as part of a memory, a reflection or a comment, not through `write` on its own. `words=` strips any image, frame or embed written straight in (`REFUSED`), and the validation then refuses them. The validation also refuses a file the writer may not use, beside the form's other errors. Once the record is saved, `take_up_word_files` runs `write`, which claims, copies and releases files. A refusal only `write` can find (a file still being prepared, too many at once) undoes the whole save and shows on the same field.
  - **Whose.** Only the writer's own. Their file from other words is copied; anyone else's is refused, even one whose own holder lets any reader copy it. An upload nobody's words hold that isn't theirs is dropped.
  - **Who sees them.** `stored_file_visible_to?`: someone who could open the community now and sees the words (`visible_to`), or an admin with an open item about them to review (`Moderation::Reviewable`, shared with the moderation photo route). An upload not yet in any words is its uploader's alone. They go out under a plain name, never the uploaded one, which could name an anonymous author.
  - **The original.** Its uploader's alone, and not while moderation hides the words. It goes when their account is deleted ([Leaving](leaving#completing-usercomplete_deletionnow)); the cleaned file stays with the words.
  - **While one is being prepared.** The words show a line in its place. The memory's page listens to each part and comment with a file being prepared (`Memory::Reading#preparing_files`) and refreshes when it is ready. `keeps-place` (`app/javascript/controllers/keeps_place_controller.js`) keeps a half-written comment and an opened fold through that refresh.
  - **Not yet.** The exit pages' copy of the words can't open their files once the member has left.
- **Files from before stored files.** They are bare blobs, marked with their uploader (`UPLOADED_BY` in the blob's metadata). `StoredFile::RehomeJob` moves them daily, and saving the words starts the same move. Until a file is moved, `Workspaces::WordFilesController` serves it, to the same people, and Active Storage's stock routes refuse it (`RefusesMemoryPhotoBlobs`). An older PDF's or recording's own metadata goes out as uploaded until then.
- **Plain wherever words are excerpted.** `body` on a written part returns `words.to_plain_text`. That's what feed cards, the "Read" link's label, the follow picker, the removal-request form and the content-warning fold read, so they show text, never markup.
- **Shown only through the part.** The memory's page and the keep-as-your-own page render `part.words` from a part already read through `visible_to`. No route renders memory words on their own, and `spec/code_smells/memories_are_read_through_visible_to_spec.rb` treats `ActionText` constants and `rich_text_words` calls as memory reads.

#### Moving the words out of `body`

`db/migrate/20261130120000_move_written_words_into_rich_text.rb` moves each written part's plain `body` into rich text: paragraphs split on blank lines, single newlines kept as `<br>`, everything escaped. It then clears `body`; a blank `body` is left as it was. Running it twice changes nothing. Going down puts the words back as plain text and destroys the rich text. That flattens anything written since: bold, italics, links and lists become their plain words, paragraphs and list items separated by blank lines. The `body` column stays, because photo captions still use it. Dropping it would mean moving captions too, for no gain.

### Drafts of the words

The memory and reflection forms keep a draft of the words in the tab only, and only once something is written: picking who sees an empty memory leaves no draft. It's encrypted under a key derived from the current sign-in (`FormDraftKey.for_session`: the session id and the server's secret). So it's unreadable after you sign out, and a new sign-in can't read it. It's cleared on save, on sign-out, and on any page that loads signed out or under another sign-in, in this tab or another. It's **not** protected from code running on the page: the key ships in the page, so encryption only keeps the draft unreadable once the sign-in has ended. See [form drafts](/docs/developer/form-drafts).

## Photos

A photo is a resource with an image, kept on Active Storage's local disk service (the storage decision: cloud storage comes later).

- **Alt text** is required once anyone but the author sees the photo, and separate from the caption: the caption (`body`) says something about the photo, the alt text (`alt_text`) describes what is in it for someone who can't see it. Both are encrypted. On a memory only its author sees, it can wait: the photo then reads "A photo, not described yet" (`photo_alt`).
- **Date taken and place** (`taken_on`, `place`) are encrypted, filled in by whoever adds the photo, and shown to anyone else only if they choose (`share_details`, off by default): `details_shown_to?(viewer)`. Reading them from the file's own metadata is not built, since that decodes the upload.
- **No raw upload is ever stored.** Before validation, the upload's bytes are re-encoded as a JPEG with `strip: true` through Active Storage's configured transformer (`MemoryResource::Photo::Cleaning`), so with the [Hot Cell](hot-cell) on (a sandboxed sibling container, off until a fork turns it on) they decode there, never in the app; with it off, libvips decodes them in the app. Only that cleaned file is attached; the raw one never becomes a blob, an upload or a backup. Whatever image came in (PNG, WebP, or an iPhone's HEIC or HEIF), it is stored and labelled `image/jpeg`.
- **What it is, not what it says.** The bytes decide whether an upload looks like an image (`Cleaning.sniffed_type`, by Marcel), since a desktop browser often sends an iPhone's `.heic` as `application/octet-stream`. The browser's label must still be an image type, blank or that generic one, so a file labelled as something else (`text/html`) is refused whatever it contains. The sniff is a prefilter, not the gate: where the bytes say nothing, Marcel falls back to the file's name, so junk named `.heic` passes it. Decoding is the real gate, and anything libvips can't decode is refused there.
- **No more than 20 MB, checked first.** An upload's declared size is checked before anything copies, sniffs or measures it: one at or over `MemoryResource::Photo::MAX_BYTES` (20 MB) skips cleaning, and the size validation refuses it with its own message. Nothing in front of Rails caps a request's body today: `config/deploy.yml` sets no request body limit for kamal-proxy, and Caddy's configuration isn't in this repo, so a large upload still reaches the app (and its disk, as Rack's temporary file) before this refuses it.
- **No more than 100 megapixels.** Before anything decodes it, `Cleaning.pixels_at` reads the width and height from the upload's header, and one over `Cleaning::MAX_PIXELS` (100,000,000) is refused with its own message (`too_large`), nothing stored. A header that doesn't give a positive width and height, from the cell or here, or a cell that fails, refuses it as not cleaned; it never counts as zero pixels. With the Hot Cell on, the cell's image analyzer reads the header (`ActiveStorage::HotCell::Client::Operations::Analyzers::Image::Vips`), so nothing in the app parses it; with it off, a lazy vips load reads only the header. The limit leaves room: an iPhone's 48 MP photo is about half of it. A phone's 200 MP mode is refused; a smaller copy of the same photo goes through. A higher limit would let one upload hold more memory while it is cleaned.
- **HEIC decodes in production.** The app image's `libvips` (Debian trixie, `--no-install-recommends`) pulls in `libheif1` and its HEVC decoder plugin (`libheif-plugin-libde265`), checked against the base image on 2026-11-29. The Hot Cell image installs those decoders by name and fails its build without the HEIF loader ([Hot Cell](hot-cell)). Changing the app's base image means checking again: run the new base image, install `libvips` as the `Dockerfile` does plus `libvips-tools` for the command, and look for `heifload` in `vips -l`.
- **The strip is checked.** The output's JPEG segment headers are read back, never its pixels; any APP1 (EXIF, XMP) or APP13 (IPTC) left behind refuses the upload. So does a file whose bytes aren't one of `ApplicationRecord::IMAGE_CONTENT_TYPES`, anything that fails to decode (an SVG, HTML named `.jpg`), any processor but vips (the one `strip` applies to; under ImageMagick uploads are refused rather than stored raw), and a blob attached by signed id, which no cleaning could have touched. Each is a validation error on `photo`.
- **Served only through visibility.** `MemoryPhotosController#show` (`memory_photo_path(resource)`) asks `MemoryResource.visible_to(Current.user)` on every request, so a block, a hide, a hide-for-me, a narrowing, a suspension or a removal for cause takes effect at once. Anything else, and anything that isn't a photo, answers not found, the same as an id that doesn't exist. It sends `Cache-Control: private, no-store`, `X-Content-Type-Options: nosniff` and `image/jpeg`, and streams the body, so no ETag gives a cache a validator.
- **The stock routes refuse it.** Active Storage's blob and representation routes (redirect and proxy) answer not found for a memory photo's blob (`RefusesMemoryPhotoBlobs`, included through `config/initializers/memory_photo_blobs.rb`), so a signed id that ever leaked can't route around the check. Avatars, logos and rich text keep them. `spec/code_smells/memory_photos_are_served_through_visibility_spec.rb` forbids building stock blob URLs or signed ids anywhere in the app, components included, outside the template's direct uploads.

Files nothing is attached to, such as a direct upload never attached or one a lost purge job left behind, are swept by the template's `UnattachedBlobsSweepJob` daily, once they are 2 days old. It never touches a blob attached anywhere: memory photos, avatars, logos or rich text (`spec/jobs/unattached_blobs_sweep_job_memories_spec.rb`).

### A photo of a person's own

`Photo` is a photo that belongs to a person (`owner`), whatever community they are in and whether or not a memory uses it. It holds the cleaned image (`image`), the original sealed for its owner (`image_original`), and an encrypted description, date and place. The description can wait: only a memory that shows the photo to someone needs one. Nothing reads this table yet. A memory's photo is still the resource above, and each one has a record here too (`MemoryResource::OwnedPhoto`, `owned_photo`), kept the same whenever the photo is saved: the same description, date and place, and the same stored files. Rails deletes a stored file only once nothing holds it, so removing the photo from the memory deletes both records and then the files, and an original let go is let go from both. `db/migrate/20261228230100_copy_memory_photos.rb` made the records for photos already here; undoing it leaves the memories' own photos and files as they were.

Both kinds go through the same cleaning and sealing, `CleansPhotoUpload`, which each model tells which attachment to clean, which keeps the original and whose it is (`cleans_photo`). The stock blob routes refuse both. A person with photos can't be destroyed, as with stored files.

### The original, encrypted

> **Never remove an old encryption key while photo originals use it. Doing so destroys those originals permanently.** Each original is encrypted with a key derived from `active_record_encryption.primary_key`. Rotating means adding a new key after the old one, never replacing it, until a re-encryption pass exists (none does yet). `bin/rails deploy:check` fails, rather than warns, when any original in the database it can reach was encrypted with a key the credentials no longer hold: "Photo originals encrypted with a key this app no longer has: N. They cannot be read again. Restore the old key to active_record_encryption.primary_key before deploying." Run on the deploying machine it sees that machine's database; to check production's own originals, run `bin/rails photo_originals:check_keys` on the server, which fails the same way. The health check blocks such a deploy too: `/up` (`HealthController`, Rails' own check underneath) answers a bare 503 ("Service unavailable": it is public, so it says nothing of the originals) while any original needs a key the new release lacks, and logs the full warning with the count once; Kamal prints the failing container's log in the deploy output, and `kamal app logs` shows it again, so Kamal never switches traffic to it and the old release keeps serving. To recover: put the old key back in `active_record_encryption.primary_key`, before the new one, and redeploy.

Once cleaning has taken an upload, its exact bytes, metadata and all, are encrypted in memory and kept as a second attachment, `photo_original` (`MemoryResource::Photo::Original`).

- **How:** AES-256-GCM with a fresh nonce for each file, stored as nonce, tag, then ciphertext, labelled `application/octet-stream` and named `original`, never anything of the person's. The authenticated data binds it to its contributor, so the same ciphertext moved under someone else's photo won't open. The key is its own, derived through `ActiveRecord::Encryption.key_generator` from the app's Active Record primary key with an info string, so no credential is added. What it was is kept in `original_content_type`, and which key encrypted it in `original_key_fingerprint` (the first 8 bytes of a SHA-256 of the key, never the key).
- **Where the plaintext is.** The ciphertext is all Active Storage is ever handed. The plaintext still exists for the length of one request: in Rack's temporary file for the upload, outside the app's control, and in the cleaning step's own temporary file, deleted as soon as cleaning is done. It is never written anywhere else.
- **Kept only after cleaning.** An upload that is refused (one it can't clean, over 100 megapixels, or over 20 MB) keeps nothing, and nothing else can attach an original (`original_kept_by_cleaning`).
- **Why:** for its contributor, and so a later autofill of the date and place can read them from it. That autofill would hand the decrypted original to the [Hot Cell](hot-cell), and needs its own review before it is built.
- **Downloading it:** `MemoryPhotos::OriginalsController#show` (`memory_photo_original_path(resource)`) gives it to the photo's contributor only, decrypted, as an attachment named `original.<type>`, with its own content type, `private, no-store` and `nosniff`, and no ETag. That holds after they leave the community or are removed, even for cause, but not while moderation has the photo hidden. Everyone else, the memory's author, admins and operators included, and any file that won't decrypt or was changed, gets an empty not found. A suspended account never reaches it. The stock Active Storage routes refuse its blob, and the guard spec forbids building a URL to it.
- **Letting it go:** whenever the photo goes, the original goes with it: the photo's own delete and both 90-day purges take the two together. When its contributor's account deletion completes, only the original goes (`let_the_original_go!`); the cleaned photo stays, credited to the deleted account ([Leaving](leaving)). Each purge job is enqueued only once the transaction commits, so one that rolls back leaves the row and the file as they were. [Keeping a reflection as one's own memory](#keeping-a-reflection-as-your-own-memory) builds the copy's photo from the original, cleaning it again and keeping it, newly encrypted for the same writer.
- **The health check:** `HealthController#show` counts unreadable photo originals, and [stored files'](/docs/developer/files-security#sealed-originals) beside them, once per process, on the first `/up`, and keeps that answer for the process's life: keys change only with a restart, and new originals always use a held key, so a running release can't newly fail. Nothing counts at boot, so asset precompiles and db tasks never run the query. A database it can't read isn't kept: `/up` fails with Rails' 500, as for any database problem, and the next check asks again. kamal-proxy calls `/up` about once a second while a deploy waits for the new release to become healthy, then stops, so the one count costs nothing after deploy (checked against the proxy configuration docs that ship in the Kamal 2.12 gem, not kamal-proxy's own source). The photo count reads the indexed `original_key_fingerprint` alone. Since Rails' stock `/up` never touched the database, a database outage during a deploy now blocks that deploy; processes already running are unaffected, since nothing asks them again.
- **Rotating the key:** every Active Record primary key the app still holds is tried in turn to decrypt, newest first, and the newest encrypts. Adding a key keeps old originals readable; removing one destroys every original encrypted with it, which is what `deploy:check` guards against.

## Reflections

A reflection is someone else's written reflection on a memory (`MemoryResource#reflection?`): a branch that stands on its own, with its own [comments](comments), tags and mentions, credited to its writer. The author's own resources are part of the memory, not reflections.

`Memory#add_reflection(by:, body:)` adds one, returned persisted or with its errors. `ReflectionPolicy#create?` allows anyone who can see the memory and whose preset allows reflecting (`may_reflect?`), in its own community, in their own name, unless the author keeps reflections to themselves (`reflect_rule: "author"`). The author doesn't reflect on their own memory; their words are part of it.

- **Found on its own.** `MemoryResource.reflections_for(viewer, tags: [], mentioning: nil)` finds reflections as items of their own, by tag and by person on the reflection itself, always inside `MemoryResource.visible_to(viewer)`, so never wider than the memory each is on.
- **When the author withdraws or deletes the memory,** or blocks its writer, the writer keeps their own reflection, but not the original: `MemoryResource.visible_to` keeps a writer's own written reflection (their words, not a photo they added) while they are a member of an open community, as the spec treats deletion like a withdrawal for reflections (until the deleted memory is purged), and `original_withdrawn_for?(writer)` is true for "the original memory was withdrawn by its author". The memory's other resources, and the comments under the reflection, stay with the memory. Sharing it again brings the reflection back for everyone.
- **Reaching the original.** `original_for(viewer)` is the memory a reflection is on, only when the viewer can see it, and nil otherwise. Views reach the original through it alone, never `memory` directly, which would hand a writer the withdrawn original. That rule also leaves moderation as it is: a writer sees their reflection when moderation hides it, as anyone sees what they wrote.
- **When the writer is removed for cause,** their reflections on others' memories are hidden from everyone else, like their memories. `MemoryResource.on_exit_page_of(writer)` holds a former member's own reflections on others' memories for 90 days, as their memories are, whether they left or were removed.

### Keeping a reflection as your own memory

A reflection is a memory attached to another memory, so when the original goes, its writer can keep theirs as a memory of their own. `MemoryResource#keep_as_memory!(visibility: "only_me")` posts a new memory through `Workspace#post_memory`: its author is the writer, in the same community, credited by name, with their words and the photos they added to the original. Each photo is re-uploaded so it is cleaned like any new one (re-encoded without its embedded location, see [Photos](#photos)), and keeps its alt text, date, place and sharing choice. Files in the words come along as copies; one still being prepared asks the writer to wait, and one that couldn't be prepared is left out. Nothing of the original author's comes along: no text, photos, mentions, tags or comments. The visibility is theirs to choose, and defaults to only them.

`keepable_by?(writer)` decides when it is offered, and `keep_as_memory!` asks it again under the reflection's row lock, so no caller that skips `ReflectionPolicy#keep_as_memory?` gets around it:

- **Once the original is out of their sight, whatever the reason, and never while it is in sight** (`original_out_of_sight_for?`, the original as their feed shows it: `Memory.visible_to(writer).hiding_authors_blocked_by(writer)`): the author deleted it (`discard!`), withdrew it from them (narrowed its visibility so they are no longer in its audience), blocked them, or was removed for cause, which hides their named memories; or the writer blocked a named author, here or everywhere. The offer looks the same whatever the reason, so its presence never tells the writer why the original went. An anonymous original stays in sight when the writer blocks its author, and after its author's removal for cause, so nothing is offered then: an offer appearing after blocking a suspect would say who wrote it.
- **Never while moderation holds the original** (`held_by_moderation?`): a hide of the author's own words on it, which a hide of the whole memory also makes, whatever else took it from them. Once the admins answer kept or changed, it is offered again.
- **Only their own written reflection,** while they still see it: a member of an open community that takes new memories, with a preset that may post them, and not hidden by moderation.
- **Once.** The reflection records the memory it became (`kept_as_memory`). If they delete that memory, whether the app's delete (`discard!`) or for good, it is offered again.

The reflection itself stays with the original and goes when the original is destroyed, so for a deleted original the offer lasts until [the purge](#when-a-memory-is-deleted), 90 days after the deletion. A memory already kept stays: it is a memory of its own.

Not yet built from the spec's data model: video, audio and documents as resources of their own (they are files in the words); the image fingerprint behind duplicate detection; a memory's topics.

## Linked memories

A member can say a memory of theirs follows from another ("This follows from…"). `MemoryLink` holds the pair: the memory that follows (`downstream`) and the one it follows (`upstream`), in the same community, by id only, never an author or a credit. Many memories may follow one; a memory follows one at most (a unique index on the links still standing).

- **Linking:** `Memory#follows_memory_id=` on the author's form, new or edit (`Memory::Linking`). The upstream must be one the picker would offer, `Memory.followable_by(author, workspace:)`: in their sight, in this community, not by someone they blocked, as their feed shows it. The picker lists the newest `PICKER_LIMIT` of those, plus the one already chosen, words first; a "Find a memory" search above it reaches older ones ([Browsing and search](browsing#the-follow-pickers-search)). Anything else, hidden, deleted, elsewhere, blocked or missing, fails with the same `not_visible`. A link that would lead back to the memory, at any depth (the walk visits each memory once), is refused as `circular` ("This would link the memory to itself through other memories"), or as `not_visible` when the way back passes through a memory out of the author's sight, so the answer never reveals a chain they can't see.
- **Changing or clearing it** is the author's own: their form replaces or deletes the link outright.
- **Taking it off:** the upstream author can take a following memory's link off their memory (`MemoryLink#remove!`, `MemoryLinkPolicy#destroy?`), after one confirming step. The route finds a link only when it is active, on the viewer's own memory, from a memory they can see; anything else answers exactly as an id that never existed. The other memory stays as it is. The link stays, marked removed, and refuses that pair again (`removed_by_upstream`, which never says who removed it, and reads as `not_visible` once the upstream is out of sight). Nothing is logged: it is the author's own page, and the record is the link itself.
- **Reading it:** `Memory#follows_for(viewer)` and `#related_for(viewer)` show each end only to a viewer who can see both, through `Memory.visible_to`, so blocks, hides, moderation and removal for cause apply at both ends. The page never counts or hints at following memories the viewer can't see. An anonymous end is credited anonymously, like anywhere else.
- **Keeping a reflection as your own** links the new memory to its original (`follow_the_original`), directly, since the original is out of the writer's sight by then; each end still shows only to someone who sees both.
- **When the upstream is deleted** it is out of everyone's sight, so the link shows nowhere; when it is purged, the foreign key takes the link and the following memory stands alone.

## Kept out of the activity feed

`Memory` does not include `Trackable`. The template's activity feed is visible to the whole workspace, so a tracked memory would announce that a private memory exists. Audit rows for memories, when they come, need their own visibility rules.

## When a memory is deleted

Deleting a memory (`discard!`, the author's delete) takes it out of everyone's sight at once (a reflection's writer still sees their own reflection until the purge, see [Reflections](#reflections)), and `Memory.purge_deleted(now:)` destroys it 90 days later (`Memory::Purging`, `DELETED_KEPT_FOR`). `DeletedMemoriesSweepJob` runs it daily (`config/recurring.yml`). Each memory is asked again inside its own transaction (`purge_if_still_deleted`), so one its author brought back (`undiscard!`) in the meantime stays, and one that can't be purged is reported (`Rails.error.report`) while the sweep goes on.

Only the author's delete may discard a memory: the purge counts 90 days from `discarded_at`, so nothing else (moderation, a removal, an admin) may set it. Deleting an already-deleted memory keeps its date, so the 90 days never start over.

Destroying it takes everything under it: its resources and reflections, the comments under it and under each reflection, mentions, taggings, the names it was shared with, and personal hides of it or of anything on it. Each photo's file is removed from storage too (Active Storage purges the blob after the destroy). A memory a writer already [kept](#keeping-a-reflection-as-your-own-memory) from one of its reflections stays: it is a memory of its own, and only its link from the purged reflection goes.

Anything still open about it is settled first, in the same transaction: an open flag on the memory, one of its resources or one of its comments, and an open removal request on one of its resources, each closes as `removed` by nobody (`settle_by_removal!`), logged like any answer, since a deletion settles a flag. None is left open, and the escalation job never takes one to the admins.

Moderation keeps its record without the content: flags (on the memory, a resource or a comment) and removal requests keep their reason, whose it was and what was decided, with their link emptied; [author reveals](moderation#admin-tools) keep who was revealed; the moderation log's rows stay. Private memories a departed author left behind have their own purge ([Leaving](leaving)).

## When an account is deleted

The foreign keys from `memories.author_id` and `memory_resources.contributor_id` to `users` are `on_delete: :restrict`, so a user row with memories can't be destroyed. That stays: deleting an account keeps the users row as a tombstone, so nothing is refused and nothing cascades ([Leaving](leaving)). `User#destroy` is for accounts with nothing to keep.

## Who may post, change and delete

`MemoryPolicy`: posting needs `Membership#may_post_memories?` in a community that accepts new memories. Only the author, while still a member, may change or delete their memory; admins and the owner may not. A removed author may also delete it from their exit page for 90 days ([Leaving](leaving)). Who may see a memory is a separate question, answered by the visibility rules.
