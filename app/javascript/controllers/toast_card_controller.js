import { Controller } from "@hotwired/stimulus"

// Shared by the cards, because Tab can go from one to the next before the first is dismissed.
let focusedBefore = null

export default class extends Controller {
  connect() {
    this.prefersReducedMotion = window.matchMedia("(prefers-reduced-motion: reduce)").matches
    this.animateIn()
  }

  disconnect() {
    this.#stopIgnoring()
  }

  rememberFocus({ relatedTarget }) {
    if (relatedTarget && !relatedTarget.closest("[data-controller~='toast-card']")) focusedBefore = relatedTarget
  }

  dismiss() {
    const fromKeyboard = this.element.querySelector(":focus-visible")
    this.element.inert = true
    if (fromKeyboard) this.#moveFocusOn()

    const duration = this.prefersReducedMotion ? 0 : 300

    this.element.style.transition = `opacity ${duration}ms ease-in`
    this.element.style.opacity = "0"

    setTimeout(() => this.element.remove(), duration)
  }

  // The next card's button, else the nearest one before, else where focus was, else the page's content.
  #moveFocusOn() {
    document.addEventListener("keydown", this.#ignoreHeldKey, true)
    document.addEventListener("keyup", this.#stopIgnoring, true)

    const content = document.getElementById("main-content")
    const places = [this.#nearestButton, focusedBefore, content].filter(Boolean)
    places.find((place) => {
      place.focus({ preventScroll: place === content })
      return document.activeElement === place
    })
  }

  get #nearestButton() {
    const cards = Array.from(this.element.parentElement.children)
    const place = cards.indexOf(this.element)
    return [...cards.slice(place + 1), ...cards.slice(0, place).reverse()]
      .filter((card) => !card.inert)
      .map((card) => card.querySelector("[data-action~='click->toast-card#dismiss']"))
      .find(Boolean)
  }

  // Until it is let go, a held Enter would press whatever gets focus next.
  #ignoreHeldKey = (event) => {
    if (event.repeat) event.preventDefault()
  }

  #stopIgnoring = () => {
    document.removeEventListener("keydown", this.#ignoreHeldKey, true)
    document.removeEventListener("keyup", this.#stopIgnoring, true)
  }

  animateIn() {
    if (this.prefersReducedMotion) {
      this.element.style.opacity = "1"
      return
    }

    this.element.style.opacity = "0"
    this.element.style.transform = "translateY(8px)"
    requestAnimationFrame(() => {
      this.element.style.transition = "opacity 300ms ease-out, transform 300ms ease-out"
      this.element.style.opacity = "1"
      this.element.style.transform = "translateY(0)"
    })
  }
}
