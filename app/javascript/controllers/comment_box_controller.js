import { Controller } from "@hotwired/stimulus"

// The box that opens into a comment's editor: pressed, it hands its focus to the field that takes its place.
// See /docs/developer/screens.
export default class extends Controller {
  pressed() {
    // The box opens just after the press; one the server sent open, with an error, keeps the focus there.
    requestAnimationFrame(() => { if (this.element.open) this.element.querySelector("lexxy-editor").focus() })
  }

  // What was written waits in it.
  close() {
    this.element.open = false
    this.element.querySelector("summary").focus()
  }
}
