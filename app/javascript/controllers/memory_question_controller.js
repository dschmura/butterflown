import { Controller } from "@hotwired/stimulus"

const OFFERED = 3
const MANY_PHOTOS = 4

// "Stuck?", under a memory's writing: other questions to answer, for as long as nothing is written or added.
// The question only changes the writing's label; it is never saved. See /docs/developer/screens.
export default class extends Controller {
  static targets = ["choice"]
  static values = { first: String, photos: String }

  connect() {
    this.show()
  }

  // Also after a refused save, whose page Turbo morphs in with the first question back.
  show() {
    this.ask(this.asked ?? this.firstValue)
    this.offer()
    this.element.hidden = this.photos.length > 0 || !this.editor.isEmpty
  }

  pick({ currentTarget }) {
    this.asked = currentTarget.textContent.trim()
    this.show()
    this.editor.focus()
  }

  ask(question) {
    const words = question === this.firstValue && this.asksAboutPhotos ? this.photosValue : question
    if (this.label.textContent === words) return

    this.label.textContent = words
    // The editor copied its label's words when it was built; this renames it.
    this.editor.setAttribute("aria-label", words)
  }

  // The last one steps aside on a phone.
  offer() {
    const others = this.choiceTargets.filter((choice) => choice.textContent.trim() !== this.label.textContent)
    this.choiceTargets.forEach((choice) => {
      const place = others.indexOf(choice)
      choice.hidden = place < 0 || place >= OFFERED
      choice.toggleAttribute("data-last", place === OFFERED - 1)
    })
  }

  // Words already there answered the question they were written under, so it stays.
  get asksAboutPhotos() {
    return this.photos.length >= MANY_PHOTOS && (this.editor.isEmpty || this.label.textContent === this.photosValue)
  }

  get photos() {
    return this.element.closest("form").querySelectorAll("[data-memory-photo]:not([data-removed]), [data-memory-new-photo]:not([data-removed])")
  }

  get writing() {
    return this.element.closest("[data-memory-writing]")
  }

  get editor() {
    return this.writing.querySelector("lexxy-editor")
  }

  get label() {
    return this.writing.querySelector(`label[for="${this.editor.id}"]`)
  }
}
