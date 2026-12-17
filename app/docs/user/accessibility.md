---
title: Accessibility Statement
description: What the app does so images and PDFs in documents can be understood without seeing them, the gaps that remain, and where you describe a file you uploaded
keywords: accessibility statement wcag aaa alt text text alternative description image pdf download link screen reader details page known gaps
---

# Accessibility Statement

The app aims to meet WCAG 2.2 at level AAA. Its automated tests check the pages they visit against those rules, in both the light and the dark theme, before a change ships. This page says what that means for the images and PDFs you add to documents, and where it still falls short.

## Text alternatives for images

Someone who can't see an image hears its text alternative instead. People write these; the app never makes one up.

- **The writer's alt text comes first.** When you add an image to a document, you can give it alt text in the editor. That is what readers hear in that document.
- **Otherwise, the file's description.** When a document's writer gives no alt text, the image uses the description its uploader wrote for the file. Its file name is never read out.
- **An SVG's own title is only a suggestion.** An SVG can carry its own title and description. The app offers them to you as a suggested description, but never uses them until you choose them and save.

## Links to PDFs

A PDF in a document is drawn as a card with a download link.

- When the PDF has a description, the link says "Download" followed by that description. PDFs with different descriptions get links that say which PDF each one downloads.
- When the writer gave the PDF a caption, a screen reader hears the caption as part of the link's name too.

## Captions on a video

Captions say what is heard in a video, for people who can't hear it or have the sound off. Readers turn them on in the video's player.

To add them to a video you uploaded, open its **Details** link, pick the language under **Captions**, and choose an SRT or WebVTT file saved as UTF-8. Add one file for each language. A new file in a language replaces the one you had, once it is ready. You can also hide captions from readers, or remove them.

If the video file already had subtitles inside it, they are listed there too, marked "Came with the video". Readers don't see them until you choose **Show**. Check them first: a subtitle track may leave out sounds that captions should describe.

## A transcript for a recording or a video

A transcript is the words of a recording as text, for people who can't hear it or would rather read. Readers open it under the player.

To add one to a recording or video you uploaded, open its **Details** link and write or paste it under **Transcript**. If the video has captions, you can fill the transcript from them, then edit it: name who is speaking, and describe sounds and sights that matter. Filling replaces what was there.

## Gaps that remain

- **Videos with no captions.** A video with speech and no captions fails WCAG 1.2.2 (Captions, level A). The app doesn't write captions or ask for them, so the person who uploaded the video has to add them.
- **Recordings with no transcript.** A recording of sound with no transcript, and no equivalent text beside it, fails WCAG 1.2.1 (Audio-only and Video-only, level A). The app doesn't write transcripts or ask for them, so the person who uploaded it has to add one.
- **Images with no text alternative.** An image whose writer gave no alt text, and whose uploader wrote no description, gets an empty text alternative. Screen readers then skip it as if it were decoration, which fails WCAG 1.1.1 (Non-text Content, level A) for any image that carries meaning. A caption, if the writer gave one, is still read. Close it by giving the image alt text in the editor, or a description on its details page.
- **PDF links that sound the same.** A PDF with neither a description nor a caption links as "Download the PDF". When a document has two or more of those, their links sound the same out of context, which falls short of WCAG 2.4.9 (Link Purpose, Link Only, level AAA). Give each PDF a description or a caption to close it.
- **Details links that sound the same.** The **Details** link under each of your own files is named with the file's caption or description. A file with neither gets a link named just "Details", so two such files in one document give you links that sound the same out of context (WCAG 2.4.9). Only you, the files' owner, see these links.

## Describing a file you uploaded

Each file you upload has a details page that only you can open, while you can still see the file. Nobody else can, including people who can see the file, and a file brought over from before the app kept uploaders has no details page at all.

- **Finding it.** In a document, a file you uploaded shows a **Details** link under its image or PDF card once it is ready. Only you see that link. The page shows the image and links back to the document.
- **The description.** Write what the file shows, or press **Use this description** to put the file's own suggestion in the field, then edit it and press **Save description**. Undo brings back what you had typed before. For a PDF, keep it short: it becomes the download link's text.
- **The file's details.** The page also lists what the file says about itself, such as the date it was taken or where. Every detail starts hidden from everyone but you. Showing the date taken puts it under the image or PDF card wherever it appears in a document. Other details you show appear only on this page for now.
