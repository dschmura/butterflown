import { Controller } from "@hotwired/stimulus"

// Moves the details page's player to a chapter's start, leaving it paused, and says so; see /docs/developer/stored-files.
export default class extends Controller {
  static targets = ["player", "list", "status"]

  connect() {
    this.reveal = () => { if (this.hasListTarget) this.listTarget.hidden = false }
    this.reveal()
    // A morphing refresh puts back the list's served `hidden` without reconnecting this controller.
    document.addEventListener("turbo:morph", this.reveal)
  }

  disconnect() {
    document.removeEventListener("turbo:morph", this.reveal)
  }

  seek({ params: { start, announcement } }) {
    if (!this.hasPlayerTarget) return

    this.playerTarget.currentTime = start
    this.statusTarget.textContent = ""
    requestAnimationFrame(() => { this.statusTarget.textContent = announcement })
  }
}
