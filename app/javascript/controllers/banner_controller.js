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
    document.addEventListener("turbo:before-cache", this.#removePlace)
    document.addEventListener("turbo:before-render", this.#liftPlace)
    document.addEventListener("turbo:render", this.#putPlaceBack)
  }

  disconnect() {
    this.element.removeEventListener("turbo:before-morph-element", this.#compare)
    this.element.removeEventListener("turbo:before-morph-attribute", this.#stayDismissed)
    this.element.removeEventListener("turbo:morph-element", this.#showNewMessage)
    document.removeEventListener("turbo:before-cache", this.#removePlace)
    document.removeEventListener("turbo:before-render", this.#liftPlace)
    document.removeEventListener("turbo:render", this.#putPlaceBack)
    this.#removePlace()
  }

  dismiss() {
    const fromKeyboard = this.element.querySelector(":focus-visible")
    this.element.hidden = true
    if (fromKeyboard) this.#focusPlace()
  }

  // An empty place where the banner was. Tab goes on from it, and a held Enter presses nothing.
  #focusPlace() {
    const place = this.#place = document.createElement("span")
    place.tabIndex = -1
    place.style.position = "absolute"
    // Later, because a refresh that removes the place is still using it when this fires.
    place.addEventListener("blur", () => setTimeout(this.#removePlaceOnceLeft))
    this.element.after(place)
    place.focus({ preventScroll: true })
    this.#removePlaceOnceLeft()
  }

  // A refresh would remove the place, and Tab would start again from the top of the page.
  #liftPlace = () => {
    this.#lifted = !!this.#place && this.#place === document.activeElement
    this.#removePlace()
  }

  #putPlaceBack = () => {
    if (this.#lifted && this.element.hidden && document.activeElement === document.body) this.#focusPlace()
    this.#lifted = false
  }

  // Leaving the window blurs the place too, but it still has the page's focus.
  #removePlaceOnceLeft = () => {
    if (this.#place !== document.activeElement) this.#removePlace()
  }

  // A refresh can turn the place into an element of the server's, which stays.
  #removePlace = () => {
    const place = this.#place
    this.#place = null
    if (place?.matches("[tabindex]:empty")) place.remove()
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
  #place = null
  #lifted = false
}
