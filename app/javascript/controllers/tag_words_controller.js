import { Controller } from "@hotwired/stimulus"

// Words to press under a line of tags: each goes into the line, or comes out of it. See /docs/developer/tags.
export default class extends Controller {
  static targets = ["line", "words", "word"]

  connect() {
    this.show()
  }

  show() {
    if (!this.hasWordsTarget) return

    this.wordsTarget.hidden = false
    this.wordTargets.forEach((button) => button.setAttribute("aria-pressed", String(this.holds(button.textContent))))
  }

  press({ currentTarget }) {
    const word = currentTarget.textContent.trim()
    const others = this.words.filter((other) => !this.same(other, word))
    this.lineTarget.value = (this.holds(word) ? others : [...others, word]).join(", ")
    // Script fills a field silently, and the form keeps only what it knows was changed.
    for (const kind of ["input", "change"]) this.lineTarget.dispatchEvent(new Event(kind, { bubbles: true }))
  }

  holds(word) {
    return this.words.some((other) => this.same(other, word))
  }

  same(one, other) {
    return one.trim().toLowerCase() === other.trim().toLowerCase()
  }

  get words() {
    return this.lineTarget.value.split(",").map((word) => word.trim()).filter(Boolean)
  }
}
