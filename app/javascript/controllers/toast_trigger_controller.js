import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static values = { template: String, region: String, debug: Boolean }

  show() {
    const template = document.getElementById(this.templateValue)
    const region = document.getElementById(this.regionValue)
    this.#logMistakes(template, region)
    if (!template?.content || !region) return

    const copy = template.content.cloneNode(true)
    Array.from(copy.children).forEach(toast => toast.addEventListener("turbo:before-morph-element", this.#stay))
    region.append(copy)
  }

  // The server never sent this toast, so a page refresh would take it away.
  #stay = (event) => {
    if (event.target === event.currentTarget && !event.detail.newElement) event.preventDefault()
  }

  #logMistakes(template, region) {
    if (!this.debugValue) return

    if (!template?.content) console.error(`toast_trigger: no <template> has the id "${this.templateValue}"`)
    if (!region) {
      console.error(`toast_trigger: no region has the id "${this.regionValue}"`)
    } else if (!region.closest("[role=status], [role=alert], [role=log], [aria-live=polite], [aria-live=assertive], output")) {
      console.error(`toast_trigger: the region "${region.id}" needs role="status", or screen readers won't read the toast`)
    }
  }
}
