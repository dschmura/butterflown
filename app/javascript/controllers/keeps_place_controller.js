import { Controller } from "@hotwired/stimulus"

// Keeps a half-written comment and an opened fold through a refresh nobody asked for; see /docs/developer/memories.
export default class extends Controller {
  // A form in a frame leaves the rest of the page as it is.
  submitted(event) {
    if (event.detail.success && !event.target.closest("turbo-frame")) this.sent = true
  }

  rendered() {
    this.sent = false
  }

  keepEditor(event) {
    if (!this.sent && event.target.localName === "lexxy-editor" && event.detail.newElement) event.preventDefault()
  }

  keepTagBox(event) {
    if (event.target.localName === "turbo-frame" && event.detail.newElement && event.target.querySelector("[data-tag-box-target='box']")) event.preventDefault()
  }

  keepOpen(event) {
    if (!this.sent && event.target.localName === "details" && event.detail.attributeName === "open") event.preventDefault()
  }
}
