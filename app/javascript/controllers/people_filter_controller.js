import { Controller } from "@hotwired/stimulus"

// Narrows a list of people to the name typed above it, ignoring case and accents. Rows that don't match
// leave the view but stay in the form, so a ticked person stays ticked. See /docs/developer/screens.
export default class extends Controller {
  static targets = ["search", "input", "list", "status", "empty"]
  static values = { one: String, other: String }

  // The box comes with the script that makes it work; without it the full list stands alone.
  connect() {
    this.searchTarget.hidden = false
  }

  filter() {
    const query = this.#plain(this.inputTarget.value)
    let shown = 0

    this.#rows.forEach((row) => {
      const matches = query === "" || this.#plain(row.textContent).includes(query)
      row.hidden = !matches
      if (matches) shown += 1
    })

    this.statusTarget.textContent = (shown === 1 ? this.oneValue : this.otherValue).replace("__COUNT__", shown)
    this.emptyTarget.hidden = shown > 0
  }

  // Enter in the search box finds; it never sends the form around it.
  stay(event) {
    event.preventDefault()
  }

  get #rows() {
    return [...this.listTarget.querySelectorAll("input[type=checkbox], input[type=radio]")].map((input) => input.closest("label"))
  }

  #plain(text) {
    return text.normalize("NFD").replace(/\p{Diacritic}/gu, "").toLocaleLowerCase().replace(/\s+/g, " ").trim()
  }
}
