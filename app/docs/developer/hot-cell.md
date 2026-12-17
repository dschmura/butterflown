---
title: Hot Cell (Active Storage sandbox)
description: Move Active Storage's image decoding into an unprivileged sibling container, how to turn it on for a fork, verify it, tune it and turn it off
keywords: hot cell hotcell active storage libvips sandbox variant analyzer cve kamal accessory heic image processing
---

# Hot Cell

Active Storage decodes uploaded images with libvips inside the Rails process, to make variants and to read their dimensions. That process holds the app's code, its credentials and its environment. CVE-2026-66066 used exactly that path: a crafted upload read `secret_key_base` back out through a thumbnail.

[Hot Cell](https://github.com/basecamp/hotcell) moves the decoding into a **cell**: a sibling container on the same host with no network, no access to the app's filesystem or environment, no capabilities, and a fresh worker process for every request. A file that exploits libvips lands in a process that holds nothing and is about to be reaped.

The template ships Hot Cell **wired but off**. Nothing changes until a fork sets `HOTCELL_ROOT`; until then Active Storage processes images in the app exactly as before.

## Run it in production

A fork's production should run the cell. Every image or PDF a document takes, and every avatar or logo original, is untrusted bytes that [Stored Files](/docs/developer/stored-files) decodes to clean.

With the cell off, the app still works, and production logs a warning at boot that uploads are processed in the web process. Image cleaning and sized copies (libvips), metadata reading (`exiftool`) and PDF cleaning (`qpdf`) then run in the app's own processes, wherever its job workers run (on the web host, under Puma, by default). An SVG is the one exception: the app's own processes never open libvips's SVG loader, so it is drawn in a child process (`bin/svg-rasterize`) that gets no environment, runs in its own process group, and is killed at a 10-second deadline.

That child is not a sandbox. It runs as the app's user, in the app's container: it can read the app's files (the SQLite databases and the stored uploads), reach the network, and use whatever the container's user can. The cell has none of that: no network, no access to the app's filesystem or environment, no capabilities, a read-only root and memory and process limits, with a fresh worker for every request. The child bounds how long an SVG draws and keeps the loader out of the app's own processes; only the cell keeps a decoder exploit away from the app's data.

## What it protects, and what it doesn't yet

| Decoding path | Off (default) | On |
|---|---|---|
| Variants (avatars, logos, rich-text images) | In the app | In the cell |
| Image analysis (width, height) | In the app | In the cell |
| Stored file details (exiftool, see [Stored Files](/docs/developer/stored-files)) | In the app; the production image and the dev container install `exiftool`, and without it nothing is recorded | In the cell, as the `stored_files.details.exiftool` operation |
| Stored image header (width, height, alpha and pages, before cleaning) | In the app, with libvips | In the cell, as the `stored_files.images.header` operation |
| Stored image cleaning, sized copies and animations | In the app, with libvips | In the cell, through Active Storage's transformer; the app reads the cleaned output's width and height with libvips |
| Stored PDF cleaning (qpdf, see [Stored Files](/docs/developer/stored-files)) | In the app; CI, the production image and the dev container install `qpdf`, and without it every PDF fails as `not_cleaned` | In the cell, as the `stored_files.pdf.qpdf` operation, in two steps (`open`, `rewrite`) |
| Stored SVG drawing (librsvg through libvips) | In a child process with a 10-second deadline; the app's own processes never open the SVG loader | In the cell, as the `stored_files.svg.draw` operation; the app reads the PNG's width and height with libvips |
| Previews (PDF, video) | Not installed | Off: `previewers = []`, so a tool later added to the app image can't start decoding there |
| `active_storage_validations` `content_type:` and `size:` | Declared type only, no decoding | Same |

**libvips stays in the app image, even with the cell on.** While the cell is off, variants and stored-file cleaning run in the app, so the library has to be there. With the cell on, stored-file cleaning, sized copies, metadata, PDF cleaning and SVG drawing run in the cell, but the app still opens the cell's cleaned image or drawn PNG with `ruby-vips` to read its width and height (`app/models/stored_file/cleaning.rb` and `app/models/stored_file/svg_drawing.rb`, `Vips::Image.new_from_buffer`). So a fork can't remove `ruby-vips`, `image_processing` or the apt package yet, though Hot Cell's README calls that removal the security improvement; those two reads would have to change first. What the cell buys today is that libvips, `exiftool` and `qpdf` never open an upload's own bytes in the app (an SVG's XML checks still run there).

The attachment guard (`spec/code_smells/attachments_are_validated_spec.rb`, see [Testing](/docs/developer/testing)) forbids validators that would decode an upload in the app to check it.

## Prerequisites

- **Rails with the variant-processor seam.** `config.active_storage.variant_processor` accepts a class from rails/rails#58384, which is on Rails `main` and unreleased. This template tracks `main`; a fork on a released Rails waits for 8.2.
- **Ruby 3.3 or newer** for the gems; the template runs Ruby 4.0.
- **A registry the host can pull from.** Kamal doesn't build or deploy accessory images, so the cell image has to be pushed somewhere. The template's default `localhost:5555` registry can't serve an accessory; use GitHub Container Registry or another remote one ([Deployment](/docs/developer/deployment)).

## How it is wired

- `config/initializers/hotcell.rb` is the only switch. It registers the `active_storage` cell and, when `HOTCELL_ROOT` is set, points `variant_processor` and `analyzers` at the Hot Cell classes and sets `previewers` to `[]`. No environment file mentions Hot Cell. In production with the cell off, it also logs a warning that uploads are processed in the web process.
- `hotcell/` is the cell image: `Dockerfile`, `Gemfile` and `Gemfile.lock`, `config.rb` (limits) and `operations/` (what the cell serves). It installs libvips, libheif's HEVC and AV1 decoders, `exiftool`, `qpdf` and `librsvg2-2` by name and nothing else, and its build fails unless libvips registers its HEIF loader and decodes a sample AVIF and a sample HEIC.
- `hotcell/media/` is the media cell's image, built from the same `hotcell/` context: its own `Dockerfile`, `config.rb` and `operations/` ([The media cell](#the-media-cell)).
- A failed variant answers its image request instead of raising: a permanent failure redirects to a placeholder image, and a transient one (a cell restarting or unreachable) answers 503 `no-store`, so the next page view fetches it again ([Security](/docs/developer/security), Image Processing).
- Gates: `hotcell_build` builds both images pre-push when `hotcell/` changes; `bundler-audit check hotcell` audits its gems pre-push and in CI; `hotcell_image_scan.yml` scans both with Trivy on pull requests that change `hotcell/`, and weekly once the `HOTCELL_SCAN` repository variable is `true`; template invariants keep the two lockfiles on one Hot Cell version and the cell's operations equal to what the initializer routes.

## The media cell

Audio and video get a second cell, built from `hotcell/media/`. It is its own image, so an app that never turns media on never builds ffmpeg. The image holds `ffmpeg` and `exiftool` (no libvips or qpdf), and it is hardened the way the image cell is: Debian's security patches, the same unprivileged `hotcell` user (uid and gid 10001), a code tree owned by root and read-only, and no setuid binaries. Its build fails unless `ffmpeg -version` and `exiftool -ver` run, ffmpeg carries the `libx264` and `aac` encoders cleaning writes with, and it has the `zscale` filter HDR video is tonemapped through (an image without it would refuse every HDR clip at run time). Build it from `hotcell/`, so it shares the cell's `Gemfile.lock`:

```sh
docker build --pull -f hotcell/media/Dockerfile hotcell
```

It serves three operations, from `hotcell/media/operations/stored_files_media.rb`:

- `stored_files.media.probe` runs `ffprobe` on the recording and answers only the format, stream and chapter fields cleaning reads (duration, codecs, channels, size, the claimed and average frame rates, rotation, colour and tags, and each chapter's start, end and tags). It takes no options.
- `stored_files.media.ffmpeg` cleans a recording into one output. The cell writes the command itself, with the one input and the one output it was handed. The app passes `args:` and, for the poster's frame, an optional `seek:` (a finite number of seconds, zero or more, as its own option and never a flag in `args`, so the allowlist of flags stays as narrow as it was). The cell writes it as `-ss` before the input, so ffmpeg reads to that second rather than decoding up to it. The cell checks every flag and value against the flags audio and video cleaning use. A value is refused before ffmpeg runs if it holds a NUL byte, a slash or a backslash (so no path or URL), or names a protocol (`concat:`, `file:`, `pipe:`, `subfile:`, `data:`) at its start or after `=` or a comma. A title like `Profile: x` still passes. So is an `-i`, a filter other than `scale`, `zscale`, `tonemap`, `format`, `fps`, `transpose`, `setsar` or `sidedata` (which deletes the HDR10 boxes an SDR output would otherwise keep), and an output format other than `mp4`, `ipod`, `mp3`, `webvtt`, `image2` or `wav` (the PCM WAV audio cleaning decodes a recording to, to measure it). `-ss` is no flag in `args` at all; the seek is its own option. One flag takes one shape of value only: `-a53cc`, only `0`, so an H.264 source's closed captions are never written back. The args must name their format with exactly one `-f`.
- `stored_files.media.leftovers` runs `exiftool` on a cleaned recording for what cleaning must have taken out: `GPS*`, `Location*` (the `com.apple.quicktime.location.*` keys), `*Make`, `*Model`, `Software`, `Encoder`, `Author`, `Artist`, `Creator`, `Title`, `Comment`, `SoftwareVersion` (`©swr`), `CreatorTool` (XMP), `*Serial*`, `ContentIdentifier` (Apple's per-capture id), `DisplayName`, `Description` and `Copyright`, every copy and unknown tag included (`-a -u`), with `MIMEType` and exiftool's own `Error` and `Warning` (it reports a read that stopped early as a warning, not an error). It answers every tag found but the file's name, and the app judges each. A tag named twice is unreadable input rather than one copy silently kept. It takes no options.

Both operations open their input only with the demuxers for the formats stored files accept: MP3, the MP4 and QuickTime family, WAV, AIFF, FLAC, Ogg, Matroska and WebM, AMR and AAC. They allow only the `file` and `pipe` protocols, and only the decoders those kinds need: the audio codecs, the PCM variants WAV and AIFF carry, H.264, HEVC, VP8, VP9, AV1, MPEG-4, three text subtitle formats, and JPEG and PNG for cover art. ffprobe refuses a whole file whose cover art it cannot decode, which is why JPEG and PNG stay. It does the same for a subtitle track, so the probe alone may also open ASS, DVD, Blu-ray, DVB and closed-caption tracks; cleaning drops them, and `ffmpeg` may not open them. So an HLS playlist that names a local file, a concat list, an SVG, a still image or a video in a codec like FFV1 is refused before it opens anything the file names. `-threads 2` fixes ffmpeg's thread count whatever the host's cores. Its default count grows with them: about 17 threads under the cap against 91 without it, measured on one host.

Its limits are in `hotcell/media/config.rb`: two workers, an 880-second deadline, a 15-second queue wait, 2 GiB of memory and 600 MiB of writes per worker, with up to four requests queued (`queue_size: 4`). The cell answers within 896 seconds, under the 900 seconds the app will wait for it.

The app uses the media cell for audio. `config/initializers/hotcell.rb` registers it as `media` with a 900-second timeout, `StoredFile::MediaTools` calls both operations to clean a recording, and the work runs on the `stored_files_media` queue. Video is in `StoredFile::Processing::CLEANED_KINDS`, so `video.enabled` in `config/stored_files.yml` (shipped `false`) is the only switch: set it to `true` and the cell opens and cleans whatever video is uploaded, so turn it on only with the media cell on and its limits as above. The pre-push `hotcell_build` and `hotcell_image_scan.yml` build both images from `hotcell/`, and the scan fails a pull request on a fixable HIGH or CRITICAL finding in either. CI installs `ffmpeg` beside `qpdf`, so the real-ffmpeg examples in `spec/config/hot_cell_media_operation_spec.rb` run there instead of skipping.

With `HOTCELL_ROOT` set and the media accessory not running, every audio upload fails as `cleaner_unavailable` after the job's retries, and the app never decodes it itself ([Reaching the media cell](/docs/developer/files-processing#reaching-the-media-cell)). Turn the media cell on, below, in the same deploy that sets `HOTCELL_ROOT`.

## Turn it on

These steps are for a fork's production host. Run them in order.

1. **Build and push the cell image**, tagged with the Hot Cell version (never `:latest`, so a rollback names an image and the running cell is identifiable):

   ```sh
   docker build --pull --platform linux/amd64 \
     --build-arg RUBY_VERSION=$(awk '/^ruby/{print $2}' .tool-versions) \
     -t <registry>/<image>-hotcell:1.2.0 hotcell
   docker push <registry>/<image>-hotcell:1.2.0
   ```

   `--platform` matches `builder.arch` in `config/deploy.yml`; an image built on Apple silicon without it fails on the host with `exec format error`.

2. **Edit `config/deploy.yml`, merging into the keys it already has.** `servers:`, `volumes:` and `env:` are already there: add these lines inside them, and never add a second `volumes:` or `env:`. YAML keeps only the last of two keys with one name, and Kamal then deploys without the storage volume that holds SQLite and the uploads, or without your secrets — and the check in step 3 still passes. `volumes:` is the top-level key (Kamal roles have no `volumes:`). The volume name carries the app's name so two apps on one host never share a socket directory. `bin/fork` doesn't rewrite this page, so in a fork replace `modelrails_base` in the sample with your app's name, the one `bin/fork` put in the storage volume's name in `config/deploy.yml`.

   ```yaml
   servers:
     web:
       options:
         group-add: 10001                              # the cell's gid; admits the app to its sockets
   volumes:
     - "modelrails_base_storage:/rails/storage"        # already there: keep it
     - "/srv/backups/modelrails_base:/backups"         # already there: keep it
     - modelrails_base_hotcell_sockets:/run/hotcell/active_storage  # $HOTCELL_ROOT/<cell name>
   env:
     clear:
       # every entry already under env.clear stays, and env.secret stays as it is
       HOTCELL_ROOT: /run/hotcell
       HOTCELL_GROUP: "10001"
   accessories:
     active_storage:
       image: <registry>/<image>-hotcell:1.2.0
       roles: [ web ]
       network: none
       volumes:
         - modelrails_base_hotcell_sockets:/run/hotcell/cell
       options:
         cpus: 2
         memory: 2g
         memory-swap: 2g
         read-only: true
         tmpfs: /tmp:rw,nosuid,nodev,noexec,size=512m
         cap-drop: ALL
         security-opt: no-new-privileges:true
         user: "10001:10001"
         pids-limit: 512
   ```

   `network: none` is an accessory key, not an option: under `options:` Kamal emits a second `--network` and Docker refuses the container. The values come from Hot Cell's [container reference](https://github.com/basecamp/hotcell/blob/master/docs/container.md); `memory` counts every worker and the tmpfs, so keep the tmpfs at 512m with `memory: 2g`.

3. **Check the command before you deploy.** Kamal's merged config doesn't show a doubled flag, so print the command it will run:

   ```sh
   bundle exec ruby -rkamal -e '
     config = Kamal::Configuration.create_from(config_file: Pathname.new("config/deploy.yml"), version: "check")
     puts Kamal::Commands::Accessory.new(config, name: :active_storage).run.flatten.join(" ")'
   ```

   `--network none` must appear exactly once.

4. **Boot the cell, then deploy the app:**

   ```sh
   kamal accessory boot active_storage
   kamal deploy
   ```

5. **Read the app's boot log** (`kamal app logs`). At boot the app asks the cell to describe itself and warns, without failing, about a cell that is unreachable, on another Hot Cell version, slower than the app waits, or in a group the app doesn't hold. With the template's limits the cell answers within 26 seconds and the app waits 30, so no `hotcell` warning lines means the cell answered on the same version with the group held. If you raise `deadline` or `queue_wait`, raise the app's `timeout:` in `config/initializers/hotcell.rb` with them; a template invariant fails when they cross.

6. **Check the running container's flags:**

   ```sh
   docker inspect <cell container> --format '{{json .HostConfig}}' | jq '{
     NetworkMode, ReadonlyRootfs, CapDrop, SecurityOpt, PidsLimit, Memory, MemorySwap, Tmpfs, Binds
   }'
   ```

   Expect `NetworkMode: "none"`, `ReadonlyRootfs: true` and `CapDrop: ["ALL"]`. Hot Cell's [conformance script](https://github.com/basecamp/hotcell/blob/master/bin/conformance) is a pre-deploy image check, not this: it supplies its own flags, so it passes against an image you're about to deploy with `cap-drop` missing.

7. **Re-run analysis for anything the cell couldn't analyze.** A transient failure (the cell restarting or unreachable) is retried by the job, ten times. A permanent one (for example a worker killed for exceeding `memory` while the limits were being tuned) is recorded: Active Storage marks the image analyzed with no dimensions and never retries it ([Hot Cell's codes reference](https://github.com/basecamp/hotcell/blob/master/docs/codes.md), What Active Storage records). After fixing the cause:

   ```ruby
   ActiveStorage::Blob.where("content_type LIKE 'image/%'").find_each do |blob|
     next unless blob.metadata["width"].nil?
     blob.update!(metadata: blob.metadata.except("analyzed"))
     blob.analyze_later
   end
   ```

### Turn on the media cell

Do this after the image cell's steps above, on the same host. The sample below is for a fork's own `config/deploy.yml`; this template's file is left as it is, and nothing here edits it for you. Merge these lines into the keys the file already has, as in step 2.

1. **Build and push the media image**, from `hotcell/` so it shares the cell's `Gemfile.lock`, with the same tag as the image cell's (the Hot Cell version, never `:latest`):

   ```sh
   docker build --pull --platform linux/amd64 \
     --build-arg RUBY_VERSION=$(awk '/^ruby/{print $2}' .tool-versions) \
     -f hotcell/media/Dockerfile \
     -t <registry>/<image>-hotcell-media:1.2.0 hotcell
   docker push <registry>/<image>-hotcell-media:1.2.0
   ```

2. **Add a second accessory and a second socket volume** to `config/deploy.yml`. The app finds a cell at `$HOTCELL_ROOT/<cell name>`, so the media cell's sockets must appear at `/run/hotcell/media` in the web container. Each image keeps its sockets in `/run/hotcell/cell` (`HOTCELL_DIR`), so the media accessory mounts its own volume there; the image cell's volume can't be shared, or the two cells would write into one directory.

   ```yaml
   volumes:
     - modelrails_base_hotcell_sockets:/run/hotcell/active_storage   # already there: keep it
     - modelrails_base_hotcell_media_sockets:/run/hotcell/media
   accessories:
     media:
       image: <registry>/<image>-hotcell-media:1.2.0
       roles: [ web ]
       network: none
       volumes:
         - modelrails_base_hotcell_media_sockets:/run/hotcell/cell
       options:
         cpus: 2
         memory: 6g
         memory-swap: 6g
         read-only: true
         tmpfs: /tmp:rw,nosuid,nodev,noexec,size=1280m
         cap-drop: ALL
         security-opt: no-new-privileges:true
         user: "10001:10001"
         pids-limit: 512
   ```

   `HOTCELL_ROOT` and `HOTCELL_GROUP` are already set for the image cell and serve both. The hardening options are the image cell's, and `network: none` is an accessory key, not an option, for the reason given in step 2. The 6g `memory` is a cgroup ceiling for the whole container, chosen with headroom over what `hotcell/media/config.rb` allows: two workers with a 2 GiB data limit each, plus the 1280m tmpfs their writes land in. The data limit caps each worker's address space and is mostly reservation, so that sum overstates what the cell really uses; the gem's configuration says not to multiply it by `concurrency`, and the cgroup bounds the real total. A ceiling reserves nothing, and one above what the host can spare protects nothing: the two cells' ceilings alone come to 8g before the app and the operating system, so give the host more than 8 GB. `cpus:` can't exceed the host's CPU count (Docker refuses a larger value). These figures, the host estimate included, are starting points worked out from those limits, not measured on a host, and Hot Cell's container reference was not available to check them against when this step was written; read its [container reference](https://github.com/basecamp/hotcell/blob/master/docs/container.md) before relying on them. Raise `memory` with the worker count.

3. **Check the command, boot the cell, then deploy.** Step 3's check works for the media accessory with its name; `--network none` must appear exactly once:

   ```sh
   bundle exec ruby -rkamal -e '
     config = Kamal::Configuration.create_from(config_file: Pathname.new("config/deploy.yml"), version: "check")
     puts Kamal::Commands::Accessory.new(config, name: :media).run.flatten.join(" ")'
   kamal accessory boot media
   kamal deploy
   ```

4. **Check it is up** the way the image cell is checked. The app's boot log (`kamal app logs`) has no `hotcell` warning line naming the `media` cell: at boot the app asks every registered cell to describe itself, and warns about one that is unreachable, on another version or in a group the app doesn't hold. Then run the `docker inspect` of step 6 against the media container, expecting `NetworkMode: "none"`, `ReadonlyRootfs: true` and `CapDrop: ["ALL"]`. The image's own health check is `hotcell-health`; check it with `docker inspect --format '{{.State.Health.Status}}' <media container>`, which should answer `healthy`. Whether Kamal itself reports an accessory's health from it was not confirmed from the repository or the gems.

After a change under `hotcell/media/`, build and push a new tag and run `kamal accessory reboot media`, as in [Upgrade it](#upgrade-it). An app deployed ahead of the media cell is refused the same way, with `cleaner_unavailable` once the retries are spent.

**Deploy order for the release that adds `stored_files.media.leftovers`.** Rebuild and push the media image and run `kamal accessory reboot media` first, then deploy the app. Audio cleaning, not only video, now reads every cleaned recording through that operation, so an app deployed ahead of the cell gets `unsupported` (which Hot Cell treats as transient) for every recording, sound included, retries each five times and then fails it as `cleaner_unavailable`. Each of those attempts runs the whole clean again before it reaches the leftover read, up to 880 seconds of encoding for a video, so the media queues back up for as long as that window lasts: rebuild the cell first.

## Tune it

| Setting | Where | Default | Keep together with |
|---|---|---|---|
| `cpus` | accessory `options:` | 2 | `OMP_NUM_THREADS` and `RAYON_NUM_THREADS` in `hotcell/Dockerfile` (both default 2): libvips and librsvg size their thread pools from the host's cores, not the quota |
| `memory` | accessory `options:` | 2g | the tmpfs size, and `concurrency × peak worker memory`; above the cell's own `memory` limit |
| `concurrency` | `hotcell/config.rb` | 4 | `pids-limit`, `memory` |
| `deadline` | `hotcell/config.rb` | 20 s | the longest image you accept, and the app's `timeout` |
| `queue_wait` | `hotcell/config.rb` | 5 s | the app's `timeout` |
| `timeout` | `HotCell.register` in `config/initializers/hotcell.rb` | 30 s | stays above `queue_wait + deadline + 1`, or every boot warns and a slow request ends in the app's timeout instead of the cell's answer |

A starting point for a small host (one vCPU, 2 GB RAM), not yet measured: `cpus: 1`, `memory: 1g` with `memory-swap: 1g`, `concurrency: 2`, `OMP_NUM_THREADS=1`, `RAYON_NUM_THREADS=1`. Hot Cell's [tuning guide](https://github.com/basecamp/hotcell/blob/master/docs/tuning.md) has the arithmetic.

## Upgrade it

The app's `hotcell-client` and the cell's `hotcell-server` must run the same version, so Dependabot leaves the Hot Cell gems alone and they move by hand, in one pull request:

1. Bump the version in `Gemfile` and `hotcell/Gemfile`; run `bundle update activestorage-hotcell-client` and, from the repository root, `BUNDLE_GEMFILE=hotcell/Gemfile bundle update hotcell-server activestorage-hotcell-server`. The lockfile-parity invariant fails if they disagree.
2. Compare the gem's `install/*.tt` templates between the two versions and apply what changed to `hotcell/`. Re-running `bin/rails hotcell:install` shows nothing: it skips files that exist.
3. After the pull request merges, build and push the new tag, change the accessory's `image:`, and run `kamal accessory reboot active_storage`. `kamal deploy` never touches accessories. A Hot Cell gem bump changes `hotcell/Gemfile.lock`, which the media image bundles too, so rebuild and push both images and reboot `active_storage` **and** `media`: a media cell left on the old version logs version skew at every boot, and after a protocol bump every audio clean ends as `cleaner_unavailable`.

The same three steps follow any change under `hotcell/` (the `Dockerfile`, `config.rb`, an operation file), gem bump or not: the cell runs the image it was last rebooted with, so a deploy of the app alone leaves it on the old code. A change under `hotcell/media/` reboots only `media`; a change to `hotcell/Gemfile.lock` or anything both images share reboots both. A release that adds an operation or an apt package says so in its changelog.

If the app deploys before the cell is rebuilt, the cell answers a new operation with `unsupported`, which `hotcell-core` treats as transient. A stored file's `StoredFile::ProcessJob` retries it five times (about 13 minutes of waits), then marks the file failed with `cleaner_unavailable`. Rebuild and reboot the cell first, or right after the deploy.

The cell's other gems (ruby-vips, ffi, …) are audited by `bin/bundler-audit check hotcell` on every push and CI run.

## Add to it

- **An attachment.** Give it `content_type:` and `size:` validations; the attachment guard requires both. Nothing changes in the cell for images.
- **A tool or a custom operation.** Add the apt packages on the reserved `RUN` placeholder in `hotcell/Dockerfile`, below the template's apt line and not on it, so upstream changes to that line merge cleanly. Put each operation in its own file under `hotcell/operations/`. The operation-parity invariant covers the gem's operations that `config/initializers/hotcell.rb` names; a custom operation's client class lives in the app, as the stored files details one does in `app/lib/stored_files/hot_cell/details/exiftool.rb`. Keep `hotcell/Gemfile` short: every gem in it is inside the blast radius.

## Change stored-file limits

The cell can't read the app's `config/stored_files.yml`, so `hotcell/operations/stored_files.rb` keeps its own copies of the numbers it enforces. A fork that changes those limits changes the cell too:

- **SVG drawing.** `StoredFilesSvgDraw` holds `SIZE` (the SVG size, 1 MB), `PIXELS` (the image pixel cap, 100,000,000) and `LONGEST_SIDE` (4096). Change `svg.size`, `image.pixels` or `image.longest_side` and change the matching constant.
- **The drawn PNG.** The same operation's `file_size` limit is 20 MB, the image size, so it can write the largest image the app keeps. Raise it with `image.size`.
- **PDF cleaning.** `StoredFilesPdfQpdf`'s `file_size` limit is 64 MB. A PDF ceiling (`pdf.size`) above that needs it raised too.

`spec/config/hot_cell_stored_files_operation_spec.rb` fails until the cell agrees with the app. Then rebuild and reboot the cell, as in [Upgrade it](#upgrade-it).

## Develop with it

The cell can run on a laptop as a plain process; a containerized cell works only on Linux, because descriptor passing doesn't cross the VM Docker uses on macOS. Install the cell's bundle once (`BUNDLE_GEMFILE=hotcell/Gemfile bundle install`), then add Hot Cell's two lines to `Procfile.dev`:

```procfile
web: HOTCELL_ROOT=$PWD/tmp/hotcell-sockets bin/rails server
cell: BUNDLE_GEMFILE=$PWD/hotcell/Gemfile HOTCELL_CONFIG=$PWD/hotcell/config.rb HOTCELL_OPERATIONS=$PWD/hotcell/operations HOTCELL_DIR=$PWD/tmp/hotcell-sockets/active_storage bundle exec hotcell --development
```

Keep `--development`: without it the cell empties the system temporary directory at boot. Under Docker Desktop the cell logs `cell.ptrace_scope_unknown` at boot, because the VM has no Yama security module; a Linux host has one.

## Turn it off, or recover it

- **Off.** Remove `HOTCELL_ROOT` and `HOTCELL_GROUP` from `env.clear` and `kamal deploy`. The app processes images itself again; the accessory can stay.
- **A cell that can't create its sockets.** If the app's deploy created the socket volume before the cell's first boot, the cell's user may not own it. `kamal accessory remove active_storage`, `docker volume rm modelrails_base_hotcell_sockets` on the host, then `kamal accessory boot active_storage` and `kamal app boot`. The media cell is the same: `kamal accessory remove media`, `docker volume rm modelrails_base_hotcell_media_sockets`, `kamal accessory boot media`. Boot the media accessory from your edited local `config/deploy.yml` before you push a `deploy.yml` change that CI would deploy, so the app never deploys pointing at a cell that isn't there.
