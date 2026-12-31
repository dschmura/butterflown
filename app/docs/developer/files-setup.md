---
title: Set Up Files and Media
description: A runbook for getting a server ready for files, including when you need the Hot Cell, how to turn on sound and video, and how to check it works
keywords: setup runbook files media hot cell when needed production audio video enable limits queue workers encryption key disk memory checklist troubleshoot
---

# Set Up Files and Media

Images and PDFs work as soon as the app is running. Sound, video and a safer production server take more. Work down this page in order, and stop when you have what you need.

## Do you need the Hot Cell?

The Hot Cell is a separate container that opens uploads, so that a harmful file can't reach your app. It comes in two parts: one for images and PDFs, and one for sound and video.

| You want | In development | In production |
| --- | --- | --- |
| Images, SVGs, PDFs, avatars and logos | No | Not required, but **turn it on before you take files from people you don't know** |
| Sound | No, with ffmpeg installed | **Yes**, the media cell |
| Video | No, with ffmpeg installed | **Yes**, the media cell |
| Captions and transcripts | No | No, but the recording they belong to needs it |
| YouTube, Vimeo and SoundCloud links | No | No |

Without it in production, sound and video are refused with "Recordings can't be added right now." The app never decodes them itself there. Images and PDFs are still cleaned, inside the app, and the log carries a warning at boot.

## 1. Set the encryption key

Uploads are encrypted with a key made from your Active Record encryption primary key. Without one, every upload fails.

- Set it as [Required Production Config](/docs/developer/required-production-config) describes.
- Keep a copy somewhere safe. If it is lost, nobody can open the originals again.
- To change it later, add the new key and **keep the old one**: see [Changing the primary key](/docs/developer/deployment#what-production-credentials-hold).

## 2. Check the tools

| Tool | For | Where it comes from |
| --- | --- | --- |
| libvips | Images | The production image and the dev container have it |
| `exiftool` | Reading a photo's details, checking a recording is clean | The same |
| `qpdf` | PDFs | The same |
| ffmpeg, with `exiftool` | Sound and video, in development | Install it on your machine, or use the [dev container](/docs/developer/local-development). In production only the media cell has it |

If you build your own image, install `libvips`, `libimage-exiftool-perl` and `qpdf` as the base `Dockerfile` does, and set the same three Thruster settings: see [Large uploads](/docs/developer/deployment#large-uploads).

## 3. Check the queue workers

`config/queue.yml` needs three workers of its own for files: `stored_files`, `stored_files_media` and `stored_files_video`. The base has them. If your fork has its own queue file, copy all three in. Without one, files of that kind wait and are never cleaned.

## 4. Set your limits

`config/stored_files.yml` holds the most your app accepts. As shipped:

| File | Largest | Other limits |
| --- | --- | --- |
| Image | 20 MB | 100 megapixels, every frame of an animation counted; kept at 4096 pixels on the longest side |
| SVG | 1 MB | 10 seconds to draw |
| PDF | 50 MB | |
| Sound | 100 MB | 30 minutes |
| Video | 500 MB | 10 minutes, 1080p, 60 frames a second |
| Captions | 1 MB | |

A workspace's admins can lower these for their own documents, or turn a kind off, in the workspace's settings. They can't raise them.

Some limits are copied inside the Hot Cell. If you change an image, SVG or PDF limit, read [Change stored-file limits](/docs/developer/hot-cell#change-stored-file-limits).

Then check the server can take it. One upload briefly needs about four times its own size on disk, and a proxy in front of the app must allow the largest one: see [Large uploads](/docs/developer/deployment#large-uploads).

### Limit how much is stored

Two more numbers in `config/stored_files.yml` cap the total. Both are in bytes, and blank means no limit.

| Setting | Caps | As shipped |
| --- | --- | --- |
| `workspace_storage` | The files of one workspace | 10 GB |
| `app_storage` | Every file the app keeps, for all workspaces together | Blank |

If your files are on the server's own disk, set `app_storage`. The database is on that disk too, and a full disk stops the whole app. Leave room for the database, the logs and an upload being prepared: on a disk with 80 GB free, 50 GB is a careful start.

```yaml
app_storage: <%= 50.gigabytes %>
```

When there is no room, a new file is refused with a message, and everything already stored keeps working. A full app is also reported to your error tracker once a day, because only you can make room.

- **What a workspace's total counts.** Each file's original and its cleaned copy, posters and captions, and files in deleted projects and documents until they are [removed for good](/docs/developer/architecture#deletion), 30 days later by default. A file added to the editor but never saved counts until it is swept, 2 days later. A workspace or project logo's original counts too. The smaller sizes made of pictures don't, and neither do people's avatars.
- **What the app's total counts.** Everything in Active Storage, so avatars and the smaller sizes too.
- **What is never refused.** A new avatar or logo, changes to text that add no files, and older files [being moved](/docs/developer/files-upgrading#the-re-homing-job). A pasted video link keeps its title and goes without its picture.
- **Where people see it.** The workspace's **Limits & Plan** page shows how much is used. Owners are told when it passes 80%.
- **It can go slightly over.** A file's cleaned copy is made after the upload was accepted, and two forms sent at the same moment can both be accepted. Set `app_storage` below what the disk holds.

To give one workspace more, override `storage_limit` on `Workspace`, for example from its plan.

## 5. Turn on the Hot Cell for images and PDFs

Follow [Turn it on](/docs/developer/hot-cell#turn-it-on). In short: build and push the cell's image, add it to `config/deploy.yml`, start it, then deploy.

## 6. Turn on sound

Follow [Turn on the media cell](/docs/developer/hot-cell#turn-on-the-media-cell). Do it in the same deploy as step 5 if you can: with the first cell on and this one missing, every recording fails as `cleaner_unavailable`.

Give the host more than 8 GB of memory for both cells and the app. That figure is worked out from the cells' limits, not measured.

Sound needs no other switch.

## 7. Turn on video

Butterflown has video on. It needs the media cell: without one, production refuses every video. To turn it off, set `video.enabled: false`. To turn it on again, once the media cell is running:

1. Set `video.enabled: true` in `config/stored_files.yml`.
2. Deploy.

The app cleans one video at a time, and a person can have ten waiting. Read [Sizing the video queue](/docs/developer/files-video#sizing-the-video-queue) before you promise people a speed.

## 8. Check it works

1. Run `bin/rails deploy:check`. It refuses if any original was sealed with a key the app no longer has.
2. Read the boot log. No `hotcell` warning means each cell answered.
3. Add one file of each kind to a document, save it, and wait for it to appear.
4. Add a photo taken on a phone. Open its details page: you should see where it was taken, marked "Only you". Download the picture as a reader sees it and check the location is gone.

## If something goes wrong

| What you see | Likely cause | What to do |
| --- | --- | --- |
| "Recordings can't be added right now." | The Hot Cell is off in production, or ffmpeg is missing in development | Step 6, or install ffmpeg |
| "Video is turned off" | Video is off in the app or the workspace | Step 7, or the workspace's settings |
| "This workspace has no room for this file." | The workspace, or the whole app, is at its storage limit | [Limit how much is stored](#limit-how-much-is-stored) |
| A file is never ready | No worker for its queue | Step 3 |
| A file failed as `cleaner_unavailable` | The cell was down or out of date through every retry | Start or [upgrade the cell](/docs/developer/hot-cell#upgrade-it), then clean it again |
| Every PDF fails as `not_cleaned` | `qpdf` is missing | Step 2 |
| An HDR video fails as `media_tool_missing` in development | Your ffmpeg was built without zimg | Use the dev container |
| Files are refused after a key change | The old key was removed | Put it back, then run `bin/rails stored_files:check_keys` |
| Other editors see "File 2" and no picture | The model doesn't answer `stored_file_visible_to?` | [Who may see a file](/docs/developer/files-security#the-record-and-who-may-see-a-file) |

To clean one file again from its original, run `stored_file.reprocess!(by: stored_file.owner)` in a console.
