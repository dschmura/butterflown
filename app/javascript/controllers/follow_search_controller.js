import { Controller } from "@hotwired/stimulus"

// Narrows "This follows from…" to the memories whose words match what is typed, asked of the server once typing
// pauses, keeping the one chosen. Without script the newest memories are offered. See /docs/developer/memories.
export default class extends Controller {
  static targets = ["search", "input", "frame", "status"]
  static values = { url: String }

  // The box comes with the script that makes it work.
  connect() {
    this.show()
  }

  // Also after a refused save, when Turbo morphs back what the server drew.
  show() {
    this.searchTarget.hidden = false
  }

  disconnect() {
    clearTimeout(this.waiting)
    clearTimeout(this.announcing)
  }

  search() {
    clearTimeout(this.waiting)
    this.waiting = setTimeout(() => this.#load(), 300)
  }

  // Enter in the search box finds; it never sends the memory form around it.
  stay(event) {
    event.preventDefault()
  }

  // Emptied first, so the same count after another search is announced again.
  loaded() {
    const found = this.frameTarget.querySelector("[data-follow-status]")
    if (!found) return

    this.statusTarget.textContent = ""
    clearTimeout(this.announcing)
    this.announcing = setTimeout(() => { this.statusTarget.textContent = found.dataset.followStatus }, 100)
  }

  #load() {
    const url = new URL(this.urlValue, window.location.origin)
    url.searchParams.set("q", this.inputTarget.value)
    const chosen = this.frameTarget.querySelector("select")?.value
    if (chosen) url.searchParams.set("chosen", chosen)
    this.frameTarget.src = url.toString()
  }
}
