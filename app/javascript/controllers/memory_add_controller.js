import { Controller } from "@hotwired/stimulus"

// "Add photos, video and more", in the writing's toolbar. See /docs/developer/screens.
export default class extends Controller {
  static targets = ["source", "menu", "link", "address", "invalid"]

  connect() {
    this.setUp()
  }

  // Once the toolbar is drawn, and again after a refused save, whose page Turbo morphs in. No button of Lexxy's, it is
  // never moved into the "…", and as a panel its menu is left out of the toolbar's own arrow keys.
  setUp() {
    const toolbar = this.editor.querySelector("lexxy-toolbar")
    if (!toolbar?.editor || this.hasMenuTarget) return

    const menu = this.sourceTarget.content.firstElementChild.cloneNode(true)
    menu.querySelector("[role=menu]").dataset.dropdownPanel = ""
    menu.querySelector("button").tabIndex = -1
    toolbar.querySelector("lexxy-link-dropdown").before(menu)
    toolbar.requestOverflowRefresh()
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
