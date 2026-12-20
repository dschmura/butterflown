---
title: PDFs
description: The risks in an uploaded PDF, what the app removes and keeps, and how PDFs work in documents and forms
keywords: pdf qpdf javascript openaction launch embedded files metadata xmp password locked encrypted download attachment sandbox
---

# PDFs

A PDF can hold scripts, other files and the name of whoever wrote it. The app rewrites it without those parts, and readers download the new one.

## The risks

| Risk | What the app does |
| --- | --- |
| A script runs when the PDF opens | Scripts, and actions that run by themselves, are removed |
| It starts a program, or sends a form somewhere | Those actions are removed. An ordinary web link stays |
| It carries another file inside | Embedded files and file attachments are removed |
| It names its author, or the program that made it | The document info and XMP metadata are removed |
| It opens inside the app's own pages | It is always sent as a download, with a policy that runs no script |
| A small PDF unpacks to an enormous one | No file made along the way may pass 64 MB |
| A crafted PDF attacks the program that reads it | `qpdf` runs in the [Hot Cell](/docs/developer/hot-cell) when it is on. In the app otherwise, with a deadline |
| Something was missed | The new file is read back. If anything that should be gone is there, it is refused |

**What stays:** what the pages show, and their links. A name written on a page is still there. So is a signature drawn on it, though a digital signature no longer verifies, because the file has changed.

A PDF that needs a password to open is refused, as `locked`.

## In a document

A PDF shows as a card with a download link. It has no preview, and no details to show or hide, because a PDF's own fields name the program that made it and not a person's choices. The upload, the save and the card are in [Files in Documents](/docs/developer/files-in-documents).

## Through a form

`holds_file :contract, kinds: %i[pdf]` gives a record one, and `holds_files :papers, kinds: %i[image pdf]` gives it a set. See [Files on Your Own Records](/docs/developer/files-on-records).

Link to the result with `stored_file_path(file.signed_id(purpose: :stored_file))`. It has no sizes.

## Cleaning PDFs

`StoredFile::PdfCleaning` (`app/models/stored_file/pdf_cleaning.rb`) rewrites an uploaded PDF without the parts that can act on their own. [Processing](/docs/developer/files-processing#processing) calls it for a stored file whose `kind` is `pdf`.

- **Entry point.** `StoredFile::PdfCleaning.clean(io)` returns the same `StoredFile::Cleaning::Cleaned` value as images, with `content_type` `application/pdf`, `extension` `pdf` and no width or height, or raises `StoredFile::Cleaning::Refused`, whose `reason` is `:not_allowed`, `:locked` or `:not_cleaned`.
- **What the bytes are.** The type is sniffed from the bytes alone. Anything but a PDF is refused as `:not_allowed`.
- **Locked PDFs.** A PDF that needs a password to open is refused as `:locked`. One that opens without a password but carries owner restrictions (no printing, no copying) is cleaned, and the copy has no encryption and no restrictions.
- **What is dropped.** Document JavaScript and JavaScript actions, `/OpenAction`, every `/AA` additional-actions entry, Launch, SubmitForm and ImportData actions, the script a 3D drawing runs when it opens (`/OnInstantiate`), embedded files and file-attachment annotations, a form's XFA, the trailer's document info (`/Info`) and XMP metadata (`/Metadata`).
- **What is kept.** Pages, their content and annotations other than file attachments. A link to a web address (a `/URI` action) is kept.
- **How.** `qpdf` decrypts the file and writes its structure as JSON, the app cuts the parts above from that JSON, and `qpdf` rewrites the file from it, linearized with object streams. Every file it hands qpdf is named `.pdf` or `.json`: Ubuntu's AppArmor profile for qpdf (26.04 and later) refuses to open anything else.
- **However it is written.** An action's name can be an object of its own, and the action only refers to it. That object goes too, so the action is left with no name and does nothing.
- **The size limit.** `FILE_SIZE` (64 MB) holds every file qpdf writes, with the cell on or off. It also holds the structure, which grows with the number of objects and not with the file's size: in a test, a PDF of 150,000 structure tags was cleaned and one of 200,000 was refused as `:not_cleaned`. A very long tagged report can reach that. With the cell off, a PDF just under the limit used about 600 MB more memory while it was cleaned.
- **Checked before it is handed back.** The rewritten file is read back with `qpdf --json`. If anything it should have dropped is still there, it is refused as `:not_cleaned` and never returned.
- **Where qpdf runs.** In the [Hot Cell](/docs/developer/hot-cell) when it is on, as the `stored_files.pdf.qpdf` operation, in two steps: `open` (decrypt, and write the structure) and `rewrite` (rewrite from the cut structure, and write the result's structure). The app cuts the structure between them, so that logic lives only in `StoredFile::PdfCleaning`. The cell takes no option but the step's name and owns qpdf's arguments; a spec keeps them equal to the app's. Each step must finish within 20 seconds, 1 GB of memory and 64 MB per file (the operation's own `file_size`; the largest PDF accepted is 50 MB). A fork that raises `pdf.size` above 64 MB raises that `file_size` too.
- **Cell failures.** A PDF the cell answers as protected is refused as `:locked`, and any other permanent failure as `:not_cleaned`. A transient failure (the cell restarting or unreachable) is raised, so the job retries the file.
- **qpdf is required.** With the cell off it runs in the app process, killed after 30 seconds per call. If `qpdf` is missing, fails or times out, the file is refused as `:not_cleaned`. An unexpected error along the way, such as a missing `qpdf` or a structure the app can't cut, is also logged as a warning and reported through `Rails.error.report` as handled; a qpdf that exits with a failure, or is killed at its deadline, is refused without a report. CI and the dev container install it beside exiftool, and the Hot Cell image carries it.
