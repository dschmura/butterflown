import { Controller } from "@hotwired/stimulus"

// Picks a photo up by its picture and lets it go on another, whose place it takes; the photo-steps controller beside
// this one moves it. The menu on each photo does the same without a mouse. See /docs/developer/screens.
export default class extends Controller {
  // Only a press on the picture: anywhere else a drag would stop its fields' text from being selected.
  press({ target }) {
    const photo = this.photoAt(target)
    if (photo?.querySelector("[data-photo-menu]") && target.closest("img, [data-photo-face]")) photo.draggable = true
  }

  release({ target }) {
    this.photoAt(target)?.removeAttribute("draggable")
  }

  start(event) {
    if (!event.target.matches?.("fieldset[draggable=true]")) return

    this.dragged = event.target
    this.dragged.dataset.dragged = ""
    event.dataTransfer.effectAllowed = "move"
    event.dataTransfer.setData("text/plain", "") // Firefox starts no drag that carries nothing.
  }

  over(event) {
    if (!this.dragged) return

    event.preventDefault()
    event.dataTransfer.dropEffect = "move"
    this.mark(this.photoAt(event.target))
  }

  drop(event) {
    if (!this.dragged) return

    event.preventDefault()
    const onto = this.photoAt(event.target)
    if (onto && onto !== this.dragged) this.dispatch("dropped", { detail: { photo: this.dragged, onto } })
  }

  // Also after Escape, or a drop anywhere else: nothing has moved.
  end() {
    if (!this.dragged) return

    this.mark(null)
    delete this.dragged.dataset.dragged
    this.dragged.removeAttribute("draggable")
    this.dragged = null
  }

  mark(photo) {
    this.element.querySelectorAll("[data-drop-here]").forEach((marked) => { if (marked !== photo) delete marked.dataset.dropHere })
    if (photo && photo !== this.dragged) photo.dataset.dropHere = ""
  }

  photoAt(target) {
    return target.closest?.("[data-memory-photo], [data-memory-new-photo]")
  }
}
