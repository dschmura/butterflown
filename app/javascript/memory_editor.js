import { configure } from "lexxy"

// Images, PDFs, audio and video upload through the community's own route; an image from another site is never taken.
configure({
  memory: {
    remoteImages: false,
    tables: false,
    codeBlocks: false,
    inlineCode: false,
    headings: []
  }
})
