import { Controller } from "@hotwired/stimulus"

// "Add photos, video and more", under the writing: all but photos goes into the words, through the editor's own upload.
// See /docs/developer/screens.
export default class extends Controller {
  static targets = ["menu", "picker", "link", "address", "invalid"]

  connect() {
    this.setUp()
  }

  // Also after a refused save, whose page Turbo morphs in: the server draws the button hidden for a browser without script.
  setUp() {
    this.menuTarget.hidden = false
  }

  choose({ params: { accept } }) {
    this.pickerTarget.accept = accept
    this.pickerTarget.click()
  }

  picked() {
    const files = [...this.pickerTarget.files]
    this.pickerTarget.value = ""
    this.upload(files)
  }

  // What was let go beside the writing and isn't a photo.
  dropped({ detail: { files } }) {
    this.upload(files)
  }

  // The editor asks for each file whether it may come in, and says why one may not.
  upload(files) {
    if (files.length > 0) this.editor.contents.uploadFiles(files, { selectLast: true })
  }

  askForLink() {
    this.linkTarget.hidden = false
    this.addressTarget.focus()
  }

  // Enter in this field adds the link; it never sends the form.
  addLink(event) {
    event.preventDefault()
    const address = this.addressOf(this.addressTarget.value.trim())
    this.markInvalid(!address)
    if (!address) return this.addressTarget.focus()

    this.closeLink()
    this.editor.focus()
    this.editor.editor.dispatchCommand("link", address)
  }

  cancelLink(event) {
    event.preventDefault()
    this.closeLink()
    this.menuTarget.querySelector("button").focus()
  }

  closeLink() {
    this.addressTarget.value = ""
    this.markInvalid(false)
    this.linkTarget.hidden = true
  }

  markInvalid(invalid) {
    this.addressTarget.setAttribute("aria-invalid", String(invalid))
    this.invalidTarget.hidden = !invalid
  }

  // People leave the https:// off; a word on its own isn't an address.
  addressOf(typed) {
    if (typed === "" || /\s/.test(typed)) return null

    try {
      const url = new URL(/^[a-z][a-z0-9+.-]*:\/\//i.test(typed) ? typed : `https://${typed}`)
      return ["http:", "https:"].includes(url.protocol) && url.hostname.includes(".") ? url.href : null
    } catch {
      return null
    }
  }

  get editor() {
    return this.element.closest("[data-memory-writing]").querySelector("lexxy-editor")
  }
}
