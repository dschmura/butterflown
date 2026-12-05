import { Controller } from "@hotwired/stimulus"

// A native <details> that behaves like a small menu: Escape closes it and puts focus back on its summary, and a
// click anywhere else closes it. Without script it is still a working disclosure.
export default class extends Controller {
  static targets = ["summary"]

  connect() {
    this.outside = (event) => {
      if (this.element.open && !this.element.contains(event.target)) this.element.open = false
    }
    document.addEventListener("click", this.outside)
  }

  disconnect() {
    document.removeEventListener("click", this.outside)
  }

  close(event) {
    if (!this.element.open) return

    event.preventDefault()
    this.dismiss()
  }

  // A Cancel inside the disclosure: closes it and puts focus back on what opened it.
  dismiss() {
    this.element.open = false
    this.summaryTarget.focus()
  }
}
