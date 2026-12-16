---
title: Files and Media
description: What files and media people can add, the two ways in, what happens to a file on its way to a reader, and which page covers each part
keywords: stored files media upload image svg pdf audio video captions transcript embed overview kinds holder signed id sgid blob
---

# Files and Media

People can add images, PDFs, sound and video to the app. The app never shows an uploaded file as it came. It keeps the upload encrypted, makes a clean copy, and shows readers the copy.

Start here, then read the page for the part you need.

## What people can add

| File | In a document | On a record of your own | Readers get | Hot Cell in production |
| --- | --- | --- | --- | --- |
| [Image](/docs/developer/files-images): PNG, JPEG, GIF, WebP, HEIC, HEIF, AVIF | Yes | Yes | A PNG or JPEG, and a moving copy of an animation | Recommended |
| [SVG](/docs/developer/files-images#drawing-svgs) | Yes | Yes | A PNG drawing of it | Recommended |
| [PDF](/docs/developer/files-pdfs) | Yes | Yes | A cleaned PDF to download | Recommended |
| [Sound](/docs/developer/files-audio): MP3, M4A, AAC, WAV, AIFF, FLAC, Ogg, Opus, WebM, AMR | Yes | Yes | An M4A in a player | **Required** |
| [Video](/docs/developer/files-video): MP4, MOV, M4V, WebM, MKV | Once you turn video on | Once you turn video on | An MP4 in a player | **Required** |
| [Captions](/docs/developer/files-captions): SRT, WebVTT | On the video's details page | On the video's details page | WebVTT in the player | Not used |
| [Transcript](/docs/developer/files-captions#transcripts) | On the recording's details page | On the recording's details page | Text folded under the player | Not used |
| [YouTube, Vimeo or SoundCloud link](/docs/developer/embeds) | Pasted as a link | No | A title and picture, then the site's player | Not used, except to clean the picture |

"Hot Cell" is the sandbox that opens uploads away from the app. [Set Up Files and Media](/docs/developer/files-setup) says when you need it.

## The two ways in

- **In a document.** The writer adds a file in the rich-text editor, Lexxy. Saving the document keeps it. See [Files in Documents](/docs/developer/files-in-documents), and [Images in a Rich-Text Field](/docs/developer/rich-text-images) to do the same for a model of your own.
- **On a record.** A form posts a file to a named slot on a record, such as a cover picture, or adds it to an ordered set. See [Files on Your Own Records](/docs/developer/files-on-records).

There is no API for files. If you add one, call the same model methods the forms call, so every check still applies: see [From an API or a job](/docs/developer/files-on-records#from-an-api-or-a-job).

## What happens to a file

1. **It arrives.** The app checks who is sending it, its type and its size. A refusal stores nothing.
2. **It is sealed.** The upload is encrypted before it is stored.
3. **It waits.** The record is `waiting` until a document is saved, then `processing`. A file posted to a record starts as `processing`.
4. **A job cleans it.** The job opens the upload, makes a new file without hidden data or active parts, and checks the result.
5. **It is ready.** Readers see the clean copy. Who they are is decided on every request, by the record that holds the file.
6. **Or it failed.** Nothing is shown, and the record keeps the reason.

[How a File Is Processed](/docs/developer/files-processing) covers steps 3 to 6 in detail.

## Which page to read

| To | Read |
| --- | --- |
| Understand what is protected, and how | [How Files Are Kept Safe](/docs/developer/files-security) |
| Get a server ready for files, and decide about the Hot Cell | [Set Up Files and Media](/docs/developer/files-setup) |
| Know the risks and rules of one kind of file | [Images and SVGs](/docs/developer/files-images), [PDFs](/docs/developer/files-pdfs), [Audio](/docs/developer/files-audio), [Video](/docs/developer/files-video), [Captions and Transcripts](/docs/developer/files-captions), [Embeds](/docs/developer/embeds) |
| Add files to your own model | [Files on Your Own Records](/docs/developer/files-on-records) |
| Add files to your own rich-text field | [Images in a Rich-Text Field](/docs/developer/rich-text-images) |
| Find out why a file is stuck or failed | [How a File Is Processed](/docs/developer/files-processing) |
| Bring an existing fork up to date | [Upgrade a Fork's Files](/docs/developer/files-upgrading) |

## Terms

- **Blob.** Active Storage's record of one set of stored bytes (`ActiveStorage::Blob`). A stored file's `upload`, `file` and `original` are each a blob attached to it.
- **Holder.** The record a stored file belongs to: a document, a user, a workspace or a project. An upload nobody has saved yet has none.
- **Hot Cell, cell, operation.** [Hot Cell](/docs/developer/hot-cell) is a sandboxed container that opens uploads away from the app; the cell is the running container. An operation is one named task the cell runs for the app, such as `stored_files.pdf.qpdf`.
- **Lexxy.** The rich-text editor behind every `rich_text_area`, the document body's included.
- **Node.** One `action-text-attachment` element in a rich-text body: a figure or a file card.
- **sgid.** A signed global id. A node's `sgid` names the record it shows, a blob or a stored file.
- **Revision.** An integer on the stored file, zero to start. A re-homing retry moves it on, as an edit will through `bump_revision!`, and a job writes only while the row is still at the revision it was enqueued with.
