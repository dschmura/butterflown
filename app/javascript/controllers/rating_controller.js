import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static values = { value: Number, url: String }
  static targets = ["star", "input"]

  initialize() {
    this.#serverValue = this.valueValue
  }

  connect() {
    this.element.addEventListener("turbo:before-morph-element", this.#remember)
    this.element.addEventListener("turbo:morph-element", this.#restore)
    document.addEventListener("turbo:submit-start", this.#noteSending)
    document.addEventListener("turbo:submit-end", this.#handBackAfterSave)
  }

  disconnect() {
    this.element.removeEventListener("turbo:before-morph-element", this.#remember)
    this.element.removeEventListener("turbo:morph-element", this.#restore)
    document.removeEventListener("turbo:submit-start", this.#noteSending)
    document.removeEventListener("turbo:submit-end", this.#handBackAfterSave)
  }

  valueValueChanged(value) {
    this.#render(value)
    this.starTargets.forEach((star, i) => star.setAttribute("aria-pressed", String(i + 1 === value)))
  }

  preview({ params: { index } }) {
    this.#render(index)
  }

  resetPreview() {
    this.#render(this.valueValue)
  }

  select({ params: { index } }) {
    this.valueValue = index
    if (this.hasInputTarget) this.inputTarget.value = index
    if (this.urlValue) this.#submit(index)
  }

  // A choice the server doesn't have yet stays. Otherwise the server's rating shows.
  #remember = ({ target, detail: { newElement } }) => {
    if (target !== this.element) return

    // A refused form comes back showing what it sent, which the server hasn't kept.
    this.#isRefused = Number(newElement?.dataset.ratingValueValue) === this.#refusedValue
    const known = this.#isRefused ? this.#refusedValue : this.#serverValue
    this.#unsaved = this.valueValue === known ? null : this.valueValue
  }

  #restore = ({ target, detail: { newElement } }) => {
    if (target !== this.element) return

    const incoming = Number(newElement.dataset.ratingValueValue)
    if (!this.#isRefused) this.#serverValue = incoming
    this.#refusedValue = null
    const keeps = this.#unsaved !== null && this.#unsaved <= this.starTargets.length
    this.valueValue = keeps ? this.#unsaved : incoming
    if (this.hasInputTarget) this.inputTarget.value = this.valueValue
    // The stars were morphed too, even when the value ends up the same.
    this.valueValueChanged(this.valueValue)
  }

  // What the form has sent is the server's to keep, change or clear. A star chosen meanwhile is not.
  #noteSending = ({ target }) => {
    if (this.#isFieldOf(target)) this.#sentValue = this.valueValue
  }

  #handBackAfterSave = ({ target, detail: { success } }) => {
    if (!this.#isFieldOf(target)) return

    const sent = this.#sentValue ?? this.valueValue
    if (success) this.#serverValue = sent
    this.#refusedValue = success ? null : sent
  }

  #serverValue = 0
  #sentValue = null
  #refusedValue = null
  #isRefused = false
  #unsaved = null

  #isFieldOf(form) {
    return this.hasInputTarget && this.inputTarget.form === form
  }

  #render(upTo) {
    this.starTargets.forEach((star, i) => {
      const filled = i < upTo
      // Semantic warning-icon token — mirrors the server-rendered filled-star
      // class (was raw text-yellow-400). Keeps hover/select in sync with the AAA
      // graphic-contrast token instead of reintroducing the raw color in JS.
      star.classList.toggle("text-warning-icon", filled)
      star.classList.toggle("text-text-muted", !filled)
      const svg = star.querySelector("svg")
      if (svg) svg.setAttribute("fill", filled ? "currentColor" : "none")
    })
  }

  async #submit(value) {
    const token = document.querySelector('meta[name="csrf-token"]')?.content
    try {
      const { ok } = await fetch(this.urlValue, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "Accept": "application/json",
          ...(token && { "X-CSRF-Token": token })
        },
        body: JSON.stringify({ value })
      })
      if (ok) this.#serverValue = value
    } catch {
      // network errors are silently ignored — host app handles them
    }
  }
}
