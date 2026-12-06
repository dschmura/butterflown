import { configure } from "lexxy"

// No upload, paste or drop of images or files: photos are parts of their own, and the server refuses an attachment.
configure({
  memory: {
    attachments: false,
    remoteImages: false,
    tables: false,
    codeBlocks: false,
    inlineCode: false,
    headings: [],
    toolbar: { upload: false }
  }
})
