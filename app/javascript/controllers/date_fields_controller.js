import { Controller } from "@hotwired/stimulus"

// A date's fields, emptied in one press.
export default class extends Controller {
  clear() {
    this.element.querySelectorAll("[data-year], select, [data-day]").forEach((field) => { field.value = "" })
    this.element.querySelector("input[type=checkbox]").checked = false
    const year = this.element.querySelector("[data-year]")
    ;["input", "change"].forEach((type) => year.dispatchEvent(new Event(type, { bubbles: true })))
    year.focus()
  }
}
