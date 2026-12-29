import { Controller } from "@hotwired/stimulus"

// The server renders the region empty, so any refresh would take away the toasts it shows.
export default class extends Controller {
  keepToasts(event) {
    if (event.target !== this.element) return event.preventDefault()

    // A page with a message of its own answers what the person did, so older toasts make way for it.
    const newPage = event.detail.newElement?.getRootNode()
    if (newPage?.querySelector("template[data-controller~='toast-flash']")) this.element.replaceChildren()
  }
}
