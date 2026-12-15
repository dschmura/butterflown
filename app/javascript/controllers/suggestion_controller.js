import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["field", "note", "status", "use"]
  static values = { text: String, announcement: String }

  // The button is served hidden, so a reader without JavaScript never meets a control that does nothing.
  connect() {
    if (this.hasUseTarget) this.useTarget.hidden = false
  }

  use() {
    const field = this.fieldTarget
    field.focus()
    field.select()
    // insertText, not value=, so one undo restores what the owner typed.
    if (!document.execCommand("insertText", false, this.textValue)) field.value = this.textValue

    this.noteTarget.hidden = false
    const described = (field.getAttribute("aria-describedby") || "").split(/\s+/).filter(Boolean)
    if (!described.includes(this.noteTarget.id)) field.setAttribute("aria-describedby", [ ...described, this.noteTarget.id ].join(" "))

    this.statusTarget.textContent = ""
    requestAnimationFrame(() => { this.statusTarget.textContent = this.announcementValue })
  }
}
