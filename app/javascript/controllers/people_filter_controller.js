import { Controller } from "@hotwired/stimulus"

// Narrows a list of people or tags to what is typed, ignoring case and accents; a hidden row stays in the form, and
// a choice with no value (picking none) never hides. See /docs/developer/screens.
export default class extends Controller {
  static targets = ["search", "input", "list", "status", "empty"]
  static values = { one: String, other: String }

  // The box comes with the script that makes it work; without it the full list stands alone.
  connect() {
    this.show()
  }

  // Also after a refused save, when Turbo morphs back what the server drew.
  show() {
    this.searchTarget.hidden = false
    if (this.inputTarget.value) this.filter()
  }

  disconnect() {
    clearTimeout(this.announcing)
  }

  filter() {
    const query = this.#plain(this.inputTarget.value)
    let shown = 0

    this.#rows.forEach((row) => {
      const name = row.querySelector("[data-filter-text]") || row
      const matches = query === "" || this.#plain(name.textContent).includes(query)
      row.hidden = !matches
      if (matches) shown += 1
    })

    this.emptyTarget.hidden = shown > 0
    this.#announce((shown === 1 ? this.oneValue : this.otherValue).replace("__COUNT__", shown))
  }

  // Enter in the search box finds; it never sends the form around it.
  stay(event) {
    event.preventDefault()
  }

  // Once typing pauses, so a screen reader hears the count, not every keystroke.
  #announce(message) {
    clearTimeout(this.announcing)
    this.announcing = setTimeout(() => { this.statusTarget.textContent = message }, 400)
  }

  // A list of links marks its rows, and the words in each to match; a list of choices is its labelled inputs.
  get #rows() {
    const marked = [...this.listTarget.querySelectorAll("[data-filter-row]")]
    if (marked.length > 0) return marked

    return [...this.listTarget.querySelectorAll("input[type=checkbox], input[type=radio]")]
      .filter((input) => input.value !== "")
      .map((input) => input.closest("label"))
  }

  #plain(text) {
    return text.normalize("NFD").replace(/\p{Diacritic}/gu, "").replace(/[‘’]/g, "'").toLocaleLowerCase().replace(/\s+/g, " ").trim()
  }
}
