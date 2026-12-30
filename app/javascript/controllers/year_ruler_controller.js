import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"

const STEPS = { ArrowRight: 1, ArrowUp: 1, ArrowLeft: -1, ArrowDown: -1, PageUp: 10, PageDown: -10, Home: -Infinity, End: Infinity }

// A ruler of years worked like a slider: one wide control, since the years are too narrow to be links of their own.
// Pressing one goes to it; the arrow keys choose one, and Enter goes. See /docs/developer/browsing.
export default class extends Controller {
  go(event) {
    this.#visit(event.target.closest("[data-year]"))
  }

  key(event) {
    if (event.metaKey || event.ctrlKey || event.altKey) return
    if (event.key in STEPS) this.#choose(this.#at + STEPS[event.key])
    else if (event.key === "Enter" || event.key === " ") this.#visit(this.#years[this.#at])
    else return

    event.preventDefault()
  }

  // Left without going anywhere, it is back at the year on the page.
  leave() {
    this.#chosen?.removeAttribute("data-chosen")
    this.#say(this.#years[this.#at])
  }

  #choose(index) {
    const year = this.#years[Math.min(Math.max(index, 0), this.#years.length - 1)]
    this.#chosen?.removeAttribute("data-chosen")
    year.setAttribute("data-chosen", "")
    year.scrollIntoView({ block: "nearest", inline: "nearest" })
    this.#say(year)
  }

  #say(year) {
    this.element.setAttribute("aria-valuenow", year.dataset.year)
    this.element.setAttribute("aria-valuetext", year.title)
  }

  #visit(year) {
    if (year) Turbo.visit(year.dataset.path)
  }

  get #years() {
    return [...this.element.querySelectorAll("[data-year]")]
  }

  get #chosen() {
    return this.element.querySelector("[data-chosen]")
  }

  // The one chosen with the keys, or the page's own, or the latest.
  get #at() {
    const years = this.#years
    const at = years.indexOf(this.#chosen ?? this.element.querySelector("[aria-current]"))
    return at < 0 ? years.length - 1 : at
  }
}
