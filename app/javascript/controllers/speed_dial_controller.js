import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["fab", "panel", "icon"]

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
