import { Controller } from "@hotwired/stimulus"

// Which of a memory's photos the open dialog shows; the modal controller beside it opens and closes the dialog.
// See /docs/developer/screens.
export default class extends Controller {
  static targets = ["slide", "position", "description"]
  static values = { position: String }

  open({ params: { index } }) {
    this.show(index)
  }

  previous(event) {
    if (this.dialog.open && !this.typing(event)) this.show(this.index - 1)
  }

  next(event) {
    if (this.dialog.open && !this.typing(event)) this.show(this.index + 1)
  }

  // In a field the arrow keys move through the word.
  typing({ target }) {
    return target.localName === "input"
  }

  show(index) {
    const total = this.slideTargets.length
    this.index = (index + total) % total
    this.slideTargets.forEach((slide, n) => { slide.hidden = n !== this.index })
    this.positionTarget.textContent = this.positionValue.replace("%{number}", this.index + 1).replace("%{total}", total)
    // Stepping leaves the focus on the button, so the picture is said with its place.
    this.descriptionTarget.textContent = this.slideTargets[this.index].querySelector("figure img").alt
  }

  // The server sends every photo hidden, whichever one is showing when the page refreshes itself.
  redraw({ target }) {
    if (target === this.element && this.dialog.open) this.show(Math.min(this.index, this.slideTargets.length - 1))
  }

  // Otherwise going back would find it open, without the browser holding the page behind it.
  shut() {
    if (this.dialog.open) this.dialog.close()
  }

  get dialog() {
    return this.element.querySelector("dialog")
  }
}
