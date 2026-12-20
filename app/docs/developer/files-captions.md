---
title: Captions and Transcripts
description: How a video's captions and a recording's transcript are added, what the app does about the risks in a caption file, and who sees them
keywords: captions subtitles srt vtt webvtt transcript accessibility track language speaker embedded hidden encrypted
---

# Captions and Transcripts

Captions are for people who can't hear a video while they watch it. A transcript is for anyone who would rather read. Their owner adds both on the recording's details page.

| | Captions | Transcript |
| --- | --- | --- |
| For | Video | Sound and video |
| How it is added | An SRT or WebVTT file, or read from inside the video | Written in the editor, or filled from a caption |
| How many | One for each language | One |
| Who sees it | Whoever sees the video, once its owner shows it | Whoever sees the recording |

Neither needs the Hot Cell. The recording does.

## The risks

| Risk | What the app does |
| --- | --- |
| A caption file carries markup or styles that change the page or the player | A new file is written from the words and their times alone. Four simple tags stay, and no styles |
| Subtitles inside a video say something its owner never noticed | They are kept hidden until the owner shows them |
| A transcript holds private speech | It is encrypted in the database and left out of the logs. Anyone who may see the recording can read it |
| A huge caption file slows the app | 1 MB at most, checked before it is read |
| Crafted text in a transcript shows someone else's file | The text is read until it stops changing, and refused if it holds any file then |
| Someone adds captions to another person's video | Only its owner can. Anyone else gets not found |

## In a document and through a form

Both belong to the recording, so they work the same wherever it is. In a document the player offers the captions, and the transcript folds under it. On a page of your own, `file.player_children` gives you the caption tracks, and `stored_files/_transcript` draws the transcript.

There is no editor button or slot for a caption file: the slot route refuses one. Link the owner to the details page with `stored_file_details_path`.

## Captions

A `ready` video's owner adds captions on [the details page](/docs/developer/files-processing#the-owners-details-page), one file per language. Each is a child of the video with `kind: "caption"`, so whoever may see the video may read its captions, and nobody else.

- **What is taken.** SubRip (`.srt`) or WebVTT (`.vtt`), as UTF-8 with or without a byte order mark, up to `caption.size` (1 MB). The bytes decide, not the name or the declared type: a file with no readable cue is refused, and so is one in an older encoding such as Windows-1252.
- **What is kept.** `StoredFile::CaptionCleaning` (`app/models/stored_file/caption_cleaning.rb`) writes a new WebVTT file from the cues alone. `<b>`, `<i>`, `<u>` and `<v Name>` stay, as do a cue's `line`, `position`, `size`, `align` and `vertical` settings. Every other tag goes and its text stays. `STYLE`, `REGION` and `NOTE` blocks go, so a caption file cannot style the player. The parse runs in the app, not in the Hot Cell: it is plain Ruby over a small text file. The file as uploaded is kept as the [sealed original](/docs/developer/files-security#sealed-originals).
- **The routes.** `StoredFiles::CaptionsController` answers `POST /files/:id/captions` (`file` and `language`), and `PATCH` (`shown`) and `DELETE /files/:id/captions/:caption_id`. Anyone but the video's owner gets not found. Adding one spends the shared upload budget and answers to the limits of the video's own workspace, as a poster does. The file is also parsed in the request, so an unreadable one is refused with a reason before anything is stored.
- **Subtitles inside the video.** Cleaning drops them from the video (`-sn`), so once it is ready `StoredFile::EmbeddedCaptions` (`app/models/stored_file/embedded_captions.rb`) reads up to 10 text tracks (`TEXT_CODECS`) from the upload and keeps each as a caption with `shown` false: only the owner sees it until they show it. A track with no words is skipped, and so are picture subtitles. A track whose language is missing or not in `LANGUAGES_BY_CODE` has no name, and its owner picks a language when showing it. They are read once (`edits["captions_read"]` on the video), so one the owner removed stays removed when the video is cleaned again. They never replace another caption. A workspace with captions turned off gets none, and an error is reported as `stored_file.captions` and leaves the video ready. A video that was ready before this existed gets its subtitles the next time it is cleaned.
- **The model.** `replace_caption!(upload:, language:, by:)` adds one, `show_caption!(shown, by:, language: nil)` on the caption shows or hides it (the language is needed only to show one that has none), and `captions` lists them. The first two raise `StoredFile::NotOwner` for anyone else, and `StoredFile::Captions::NotCaptionable` for a language outside `StoredFile::Captions::LANGUAGES`; `replace_caption!` raises it too for a file that is not a `ready` video.
- **Language.** The owner picks from `LANGUAGES`, a tag and the language's own name. The tag becomes the `<track>`'s `srclang` and the name its `label`.
- **Replacing.** A new caption replaces the earlier one in its language once it is `ready`, so one that fails leaves the earlier one in place.
- **Copies.** A video copied into other writing takes its `ready` captions along, each a file of its own that stays shown or hidden as it was. A copied caption never replaces another; one the owner adds to the copy does.
- **Not yet.** Audio takes no captions, since browsers draw none on `<audio>`. Give it a [transcript](#transcripts).

## Transcripts

A recording of sound or a video holds one transcript: rich text, encrypted where it is stored (`has_rich_text :transcript, encrypted: true`), that whoever may see the recording may read. `StoredFile::Transcript` is `app/models/stored_file/transcript.rb`.

- **Writing it.** The owner writes it in the editor on [the details page](/docs/developer/files-processing#the-owners-details-page), or fills it from one of a video's `ready` captions, which replaces what it held. The editor takes no files, and the model refuses a transcript that holds a picture, a player or an attachment, because the transcript is drawn inside its recording's own figure. A transcript holds 500,000 characters of HTML at most (`Transcript::LENGTH`).
- **Filled from captions.** Each change of speaker (`<v Name>`) and each silence of 2 seconds (`CaptionCleaning::PAUSE`) starts a paragraph, and a speaker's name leads theirs in bold. It is a start, not a finished transcript: the owner adds what captions leave out. At most 5,000 paragraphs are filled (`Transcript::PARAGRAPHS`).
- **The route.** `PATCH /files/:id/transcript` (`StoredFiles::TranscriptsController`) takes `stored_file[transcript]` to save, or `caption_id` to fill. Anyone but the owner gets not found. `transcript` is filtered from the logs. One person may save 30 times in 3 minutes.
- **The model.** `write_transcript!(html, by:)`, `fill_transcript!(caption, by:)` and `transcript?`. The first two raise `StoredFile::NotOwner` for anyone else and `StoredFile::Transcript::NotTranscribable` for a file that is not a recording, or a caption that is not a `ready` one of its own.
- **Reading it.** In a document it is folded under the player in a `<details>`, opened from the keyboard or with a press. `config/initializers/action_text_rendering.rb` lets `details` and `summary` through the readers' sanitizer. A recording with no transcript draws nothing.
- **Copies.** A copy takes the transcript as it was when the copy was made. Later edits to either leave the other alone.
- **Limits.** Nothing asks an owner for a transcript. A transcript in another language than the page is not marked with that language, so a screen reader may read it with the page's voice (WCAG 3.1.2).
