import { configure } from "lexxy"

// A memory's or a reflection's words: a few formats and links. No upload, paste or drop, remote image, table,
// code or heading; photos are parts of their own, and the server refuses an attachment anyway.
configure({
  memory: {
    attachments: false,
    remoteImages: false,
    tables: false,
    codeBlocks: false,
    inlineCode: false,
    markdown: false,
    headings: [],
    toolbar: { upload: false }
  }
})
