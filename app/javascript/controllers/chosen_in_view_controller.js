import { Controller } from "@hotwired/stimulus"

// Opens a row that scrolls sideways at the link for the page being shown, without moving the page itself.
export default class extends Controller {
  connect() {
    const chosen = this.element.querySelector("[aria-current]")
    if (!chosen) return

    const [row, link] = [this.element, chosen].map((element) => element.getBoundingClientRect())
    this.element.scrollLeft += link.left + link.width / 2 - (row.left + row.width / 2)
  }
}
