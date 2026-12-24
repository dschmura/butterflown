import { Controller } from "@hotwired/stimulus"

// Dismiss for the banner announcement strip. The controller sits on the banner root
// (data-controller="banner"); the trailing close button fires banner#dismiss. Hiding
// is immediate (no transition) so it behaves correctly under prefers-reduced-motion.
//
// Hidden rather than removed: Turbo's next refresh would put a removed banner back.
//
// Persistence (keeping a banner dismissed across page loads) is intentionally the host
// app's call — it needs a stable banner identity + a storage policy (cookie/localStorage).
// Extend this controller in the app if you need it.
export default class extends Controller {
  connect() {
    this.element.addEventListener("turbo:before-morph-element", this.#compare)
    this.element.addEventListener("turbo:before-morph-attribute", this.#stayDismissed)
    this.element.addEventListener("turbo:morph-element", this.#showNewMessage)
  }

  disconnect() {
    this.element.removeEventListener("turbo:before-morph-element", this.#compare)
    this.element.removeEventListener("turbo:before-morph-attribute", this.#stayDismissed)
    this.element.removeEventListener("turbo:morph-element", this.#showNewMessage)
  }

  dismiss() {
    this.element.hidden = true
  }

  // Dismissing one message says nothing about the next one shown in its place.
  #compare = ({ target, detail: { newElement } }) => {
    if (target !== this.element || !newElement) return

    this.#keepHidden = this.element.hidden && this.element.textContent === newElement.textContent
  }

  #stayDismissed = (event) => {
    if (event.target === this.element && event.detail.attributeName === "hidden" && this.#keepHidden) {
      event.preventDefault()
    }
  }

  #showNewMessage = ({ target, detail: { newElement } }) => {
    if (target === this.element && !this.#keepHidden) this.element.hidden = newElement.hidden
  }

  #keepHidden = false
}
