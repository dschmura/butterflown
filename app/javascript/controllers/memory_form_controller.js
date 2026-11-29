import { Controller } from "@hotwired/stimulus"

// Shows the content warning as the feed will, while the author types it.
export default class extends Controller {
  static targets = ["warning", "preview"]

  preview() {
    const label = this.warningTarget.value.trim()
    const { template, empty } = this.previewTarget.dataset
    this.previewTarget.textContent = label ? template.replace("%{label}", label) : empty
  }
}
