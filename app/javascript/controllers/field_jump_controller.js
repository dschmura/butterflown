import { Controller } from "@hotwired/stimulus"

// A link to a field on the same page ("Comment") moves focus into the field, not just the scroll position.
// Without script the link still scrolls there.
export default class extends Controller {
  go(event) {
    const field = document.getElementById(this.element.hash.slice(1))
    if (!field) return

    event.preventDefault()
    // Unseen in a closed box, a field takes no focus.
    field.closest("details:not([open])")?.setAttribute("open", "")
    field.scrollIntoView({ block: "center" })
    field.focus({ preventScroll: true })
  }
}
