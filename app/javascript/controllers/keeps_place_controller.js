import { Controller } from "@hotwired/stimulus"

// Keeps a half-written comment and an opened fold through a refresh nobody asked for; see /docs/developer/memories.
export default class extends Controller {
  submitted(event) {
    if (event.detail.success) this.sent = true
  }

  rendered() {
    this.sent = false
  }

  keepEditor(event) {
    if (!this.sent && event.target.localName === "lexxy-editor" && event.detail.newElement) event.preventDefault()
  }

  keepOpen(event) {
    if (!this.sent && event.target.localName === "details" && event.detail.attributeName === "open") event.preventDefault()
  }
}
