import { Controller } from "@hotwired/stimulus"

// A date's fields, emptied in one press.
export default class extends Controller {
  static targets = ["error"]

  clear() {
    this.errorTargets.forEach((error) => this.takeAway(error))
    this.element.querySelectorAll("[data-year], select, [data-day]").forEach((field) => { field.value = "" })
    this.element.querySelector("input[type=checkbox]").checked = false
    const year = this.element.querySelector("[data-year]")
    ;["input", "change"].forEach((type) => year.dispatchEvent(new Event(type, { bubbles: true })))
    year.focus()
  }

  // It was about what was there.
  takeAway(error) {
    this.element.querySelectorAll("[aria-invalid=true]").forEach((field) => {
      field.setAttribute("aria-invalid", "false")
      field.setAttribute("aria-describedby", field.getAttribute("aria-describedby").split(" ").filter((id) => id !== error.id).join(" "))
    })
    error.remove()
  }
}
