---
title: Longer Videos
description: How a member asks the site admins to allow one video past the usual length and size, and how to change how long is allowed
keywords: longer video length limit 90 minutes performance request ask permission operator site admin approve decline lapse
---

# Longer Videos

A video in a memory is usually held to the limits in [`config/stored_files.yml`](/docs/developer/files-setup). A recording of a performance can run past them, so a member can ask the site admins (operators) to allow one longer video.

## Change what is allowed

Every number is in `config/longer_videos.yml`, and nothing else holds a copy. Change it and deploy.

| Key | Meaning |
| --- | --- |
| `enabled` | Whether members may ask, and whether a yes can be used |
| `minutes` | The longest video a yes allows |
| `megabytes` | The largest |
| `good_for_days` | How long a yes waits to be used |

Before you raise them, check what has to carry the video:

- **The upload.** One request carries the whole file, up to `MAX_REQUEST_BODY` within `HTTP_READ_TIMEOUT` (`Dockerfile`).
- **The conversion.** One ffmpeg run is stopped after `StoredFile::MediaTools::DEADLINE` seconds and at `FILE_SIZE` bytes, and the [media cell](/docs/developer/hot-cell) holds the same two limits.

**It is on in development and off in production.** A long recording can't yet be sure of getting through either of those.

## How it goes

1. **The editor measures a picked video before sending it** (`editor_messages_controller.js`), for every editor, whether or not asking is on. One past the limit is left out, with its length. One the browser can't read goes ahead, and the server measures it.
2. **"Ask to add a longer video"** opens a page of its own in a new tab, so nothing typed is lost, with the length and size filled in and room for a line about it. It is offered only for a video a yes could cover.
3. **The site admins** get a notification, and answer on "Longer videos" in [Operations](/docs/developer/operations). They see who asked, where, the length, the size and the note, never the memory.
4. **A yes** (`LongerVideoRequest`) allows one video, for that person in that community, until it lapses. The editor then states the longer limits.

## What uses a yes

- An upload larger than the usual size takes it when it is declared. A longer one takes it when the job measures its length. A video within the usual limits never does.
- `use_for!` marks the file (`stored_files.longer_video`), and that mark is what every later limit reads. Cleaning it again or copying it needs no second yes, and the request can be deleted without touching the video.
- A yes is used once its video is being prepared or is ready. While the upload is unfinished or has failed, the next try takes it over.
- A yes outranks a community's own lower limits, but not a community that turned video off.

One request per person and community waits at a time, held by a partial unique index. Requests are deleted after 180 days (`LongerVideoRequestSweepJob`) and when an account's deletion completes. The note is encrypted, and what happens to a request is logged where only the site admins read it.
