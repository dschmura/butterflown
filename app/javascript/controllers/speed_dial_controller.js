import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["fab", "panel", "icon"]

  connect() {
    document.addEventListener("keydown", this.#closeOnEscape)
    this.element.addEventListener("focusout", this.#closeOnFocusOut)
  }

  disconnect() {
    document.removeEventListener("keydown", this.#closeOnEscape)
    this.element.removeEventListener("focusout", this.#closeOnFocusOut)
  }

  // A refresh can replace an open panel with a closed one.
  panelTargetConnected(panel) {
    this._showState(!panel.hidden)
  }

  toggle() {
    const open = this.panelTarget.hidden
    this._setOpen(open)
  }

  closeOnClickOutside(event) {
    if (!this.element.contains(event.target)) this._setOpen(false)
  }

  #closeOnEscape = (event) => {
    if (event.key !== "Escape" || event.defaultPrevented) return
    if (!this.hasPanelTarget || this.panelTarget.hidden || this.#isCovered) return

    event.preventDefault()
    if (this.panelTarget.contains(document.activeElement)) this.fabTarget.focus()
    this._setOpen(false)
  }

  // A press between the actions focuses what is around the speed dial, or nothing. It hasn't left the dial.
  #closeOnFocusOut = ({ relatedTarget }) => {
    if (!relatedTarget || relatedTarget.contains(this.element) || this.element.contains(relatedTarget)) return

    if (this.hasPanelTarget && !this.#isCovered) this._setOpen(false)
  }

  // A modal dialog that this speed dial isn't in is on top of it.
  get #isCovered() {
    return [...document.querySelectorAll("dialog:modal")].some((dialog) => !dialog.contains(this.element))
  }

  _setOpen(open) {
    this.panelTarget.hidden = !open
    this._showState(open)
  }

  _showState(open) {
    if (this.hasFabTarget) this.fabTarget.setAttribute("aria-expanded", String(open))
    if (this.hasIconTarget) {
      this.iconTarget.style.transform = open ? "rotate(45deg)" : ""
    }
  }
}
