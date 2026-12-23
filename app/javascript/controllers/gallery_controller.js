import { Controller } from "@hotwired/stimulus"

// Index-aware lightbox coordinator. Triggers are any [data-gallery-index-param]
// elements inside this controller's scope, in DOM order. On open/prev/next it
// swaps the shared dialog image's src/alt, updates caption + counter, and
// dispatches "gallery:navigated" {index} so a host (e.g. a media stage) can
// stay in sync. Focus-trap/escape/restore stay in the reused modal controller.
export default class extends Controller {
  static targets = ["image", "caption", "count"]

  connect() {
    this.element.addEventListener("turbo:before-morph-element", this.#keepPicture)
    this.element.addEventListener("turbo:morph-element", this.#redraw)
  }

  disconnect() {
    this.element.removeEventListener("turbo:before-morph-element", this.#keepPicture)
    this.element.removeEventListener("turbo:morph-element", this.#redraw)
  }

  open({ params: { index } }) {
    this.show(index ?? 0)
  }

  prev() { this.show(this.index - 1) }
  next() { this.show(this.index + 1) }

  show(index) {
    const items = this.items
    if (items.length === 0) return
    this.index = ((index % items.length) + items.length) % items.length
    this.#draw(items)
    this.dispatch("navigated", { detail: { index: this.index } })
  }

  // The server sends the lightbox empty, whatever picture is showing in it.
  #keepPicture = (event) => {
    if (this.#isShowing && this.#drawn.includes(event.target)) event.preventDefault()
  }

  #redraw = ({ target }) => {
    if (target !== this.element || !this.#isShowing) return

    const items = this.items
    // Closed as Escape would, so the modal controller puts focus back.
    if (items.length === 0) return this.#dialog.dispatchEvent(new Event("cancel", { cancelable: true }))

    const { index, src } = this
    const isShown = (item) => item?.dataset.gallerySrcParam === src
    // A picture the server removed gives its place to the one after it.
    if (!isShown(items[index])) {
      const moved = items.findIndex(isShown)
      this.index = moved === -1 ? Math.min(index, items.length - 1) : moved
    }
    this.#draw(items)
    if (this.index !== index || this.src !== src) this.dispatch("navigated", { detail: { index: this.index } })
  }

  #draw(items) {
    const { gallerySrcParam: src, galleryAltParam: alt, galleryCaptionParam: caption } =
      items[this.index].dataset
    this.src = src
    if (this.imageTarget.getAttribute("src") !== src) this.imageTarget.src = src
    this.imageTarget.alt = alt || ""
    if (this.hasCaptionTarget) this.captionTarget.textContent = caption || ""
    if (this.hasCountTarget) this.countTarget.textContent = `${this.index + 1} / ${items.length}`
  }

  get #drawn() {
    return [...this.imageTargets, ...this.captionTargets, ...this.countTargets]
  }

  get #dialog() {
    return this.hasImageTarget ? this.imageTarget.closest("dialog") : null
  }

  get #isShowing() {
    return this.index !== undefined && Boolean(this.#dialog?.open)
  }

  get items() {
    return [...this.element.querySelectorAll("[data-gallery-index-param]")]
  }
}
