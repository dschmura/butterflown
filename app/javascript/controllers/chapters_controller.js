import { Controller } from "@hotwired/stimulus"

// Moves the details page's player to a chapter's start, leaving it paused; see /docs/developer/stored-files.
export default class extends Controller {
  static targets = ["player", "list"]

  connect() {
    if (this.hasListTarget) this.listTarget.hidden = false
  }

  seek({ params: { start } }) {
    if (this.hasPlayerTarget) this.playerTarget.currentTime = start
  }
}
