import { Controller } from "@hotwired/stimulus"
import * as topLayer from "overlays/top_layer"

export default class extends Controller {
  static targets = ["trigger", "panel", "chevron"]

  #mousePressed = false

  connect() {
    document.addEventListener("keydown", this.#closeOnEscape)
    document.addEventListener("mousedown", this.#noteMousePress, true)
    this.element.addEventListener("focusout", this.#closeOnFocusOut)
  }

  disconnect() {
    document.removeEventListener("keydown", this.#closeOnEscape)
    document.removeEventListener("mousedown", this.#noteMousePress, true)
    this.element.removeEventListener("focusout", this.#closeOnFocusOut)
  }

  // A panel arrives closed from a refresh, or open but out of the top layer from Turbo's page cache.
  panelTargetConnected() {
    if (this.hasTriggerTarget) this._setOpen(false)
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
    if (this.panelTarget.hidden || this.#isCovered) return

    event.preventDefault()
    if (this.panelTarget.contains(document.activeElement)) this.triggerTarget.focus()
    this._setOpen(false)
  }

  // Closing before the mouse button is up can move the page and lose the click, so the click closes it.
  // The browser moves focus before the timeout runs.
  #noteMousePress = () => {
    this.#mousePressed = true
    setTimeout(() => { this.#mousePressed = false })
  }

  // A click on plain text focuses what is around the menu, or nothing. It hasn't left the panel.
  #closeOnFocusOut = ({ relatedTarget }) => {
    if (this.#mousePressed || !relatedTarget) return
    if (relatedTarget.contains(this.element) || this.element.contains(relatedTarget)) return

    if (!this.#isCovered) this._setOpen(false)
  }

  // A modal dialog that this menu isn't in is on top of it.
  get #isCovered() {
    return [...document.querySelectorAll("dialog:modal")].some((dialog) => !dialog.contains(this.element))
  }

  _setOpen(open) {
    // No-op unless anchor-positioned (`position: fixed`); top_layer.js refuses the
    // pre-Baseline `absolute` fallback, where promotion would tear the panel off-screen.
    if (open) {
      this.panelTarget.hidden = false
      topLayer.enable(this.panelTarget)
      topLayer.show(this.panelTarget)
    } else {
      topLayer.hide(this.panelTarget)
      topLayer.disable(this.panelTarget)
      this.panelTarget.hidden = true
    }
    this.triggerTarget.setAttribute("aria-expanded", String(open))
    this.triggerTarget.dataset.state = open ? "open" : "closed"
    if (this.hasChevronTarget) {
      this.chevronTarget.dataset.state = open ? "open" : "closed"
    }
  }
}
