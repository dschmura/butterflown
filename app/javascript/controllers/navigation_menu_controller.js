import { Controller } from "@hotwired/stimulus"
import * as topLayer from "overlays/top_layer"

// The APG disclosure navigation pattern, plus hover for a mouse.
export default class extends Controller {
  static targets = ["trigger", "content"]

  #closeTimer
  #dialogsBehind = []
  #openedByPointer = false
  #opensOnClick = false
  #mouseIsOver = false
  #mousePressed = false

  connect() {
    document.addEventListener("mousedown", this.#noteMousePress, true)
    document.addEventListener("pointerover", this.#closeForMouseElsewhere)
    document.addEventListener("focusin", this.#closeForFocusElsewhere)
  }

  disconnect() {
    document.removeEventListener("mousedown", this.#noteMousePress, true)
    document.removeEventListener("pointerover", this.#closeForMouseElsewhere)
    document.removeEventListener("focusin", this.#closeForFocusElsewhere)
    clearTimeout(this.#closeTimer)
  }

  // A panel arrives closed from a refresh, or open but out of the top layer from Turbo's page cache.
  contentTargetConnected(panel) {
    topLayer.disable(panel)
    panel.hidden = true
    this.#showStateOnTrigger()
  }

  // Hovering has just opened the flyout when the mouse clicks, so that click leaves it open.
  toggle(event) {
    const byPointer = event.detail > 0
    if (this.#isOpen && !(byPointer && this.#opensOnClick)) return this.#hide()

    this.#show({ byPointer })
    this.#opensOnClick = false
  }

  // 0.27.0's component calls this and scheduleClose with mouse events, which have no pointerType.
  open({ pointerType = "mouse" }) {
    if (pointerType !== "mouse") return

    this.#mouseIsOver = true
    clearTimeout(this.#closeTimer)
    if (this.#isOpen) return

    this.#show({ byPointer: true })
    this.#opensOnClick = true
  }

  scheduleClose({ pointerType = "mouse" }) {
    if (pointerType !== "mouse") return

    this.#mouseIsOver = false
    if (this.#openedByPointer) this.#closeSoon()
  }

  closeOnEscape(event) {
    if (!this.#isOpen || this.#isCovered || event.defaultPrevented) return

    event.preventDefault()
    this.#hide()
  }

  // relatedTarget is null when the window loses focus, and when focus goes to nothing on the page.
  closeOnFocusOut({ relatedTarget }) {
    if (!this.#mousePressed && relatedTarget && !this.element.contains(relatedTarget)) this.#hide()
  }

  // The click that closes a dialog arrives here once the dialog is gone.
  closeOnClickOutside({ target }) {
    const dialog = target.closest("dialog")
    if (dialog && !dialog.contains(this.element)) return

    if (!this.element.contains(target)) this.#hide()
  }

  closeForAnother({ target }) {
    if (target !== this.element) this.#hide()
  }

  // When a dialog in the panel is removed, the mouse and focus go without a pointerleave or a focusout.
  #closeForMouseElsewhere = ({ target }) => {
    if (this.#mouseIsOver && !this.element.contains(target)) this.scheduleClose({})
  }

  // Closing before the mouse button is up can move the page and lose the click, so the click closes it.
  // The browser moves focus before the timeout runs.
  #noteMousePress = () => {
    this.#mousePressed = true
    setTimeout(() => { this.#mousePressed = false })
  }

  #closeForFocusElsewhere = ({ target }) => {
    if (!this.#mousePressed && !this.#openedByPointer && !this.element.contains(target)) this.#hide()
  }

  // Behind a dialog it keeps trying. Focus the dialog then gives back to the panel holds it open.
  #closeSoon({ wasCovered = false } = {}) {
    clearTimeout(this.#closeTimer)
    this.#closeTimer = setTimeout(() => {
      if (this.#isCovered) return this.#closeSoon({ wasCovered: true })

      const inUse = wasCovered ? this.#focusInPanel : this.#panelInUse
      if (!inUse) this.#hide({ preventScroll: true })
    }, 150)
  }

  get #isOpen() {
    return this.hasContentTarget && !this.contentTarget.hidden
  }

  // A modal dialog that opened after the flyout, from in it or not, is on top of it.
  get #isCovered() {
    return this.#openDialogs.some((dialog) => !this.#dialogsBehind.includes(dialog))
  }

  get #openDialogs() {
    return [...document.querySelectorAll("dialog:modal")]
  }

  get #focusInPanel() {
    return this.hasContentTarget && this.contentTarget.contains(document.activeElement)
  }

  // Focus from the keyboard, or in a text field. A clicked link has focus too, but is done with.
  get #panelInUse() {
    return this.hasContentTarget && this.contentTarget.querySelector(":focus-visible")
  }

  #show({ byPointer }) {
    if (!this.hasContentTarget || this.#isOpen) return

    this.#openedByPointer = byPointer
    this.#dialogsBehind = this.#openDialogs
    this.contentTarget.hidden = false
    // No-op unless the flyout is anchor-positioned; see overlays/top_layer.js.
    topLayer.enable(this.contentTarget)
    topLayer.show(this.contentTarget)
    this.#showStateOnTrigger()
    this.dispatch("open")
  }

  #hide(focusOptions) {
    // Focus comes back to the panel when a dialog opened from it closes.
    if (this.#isCovered) return

    clearTimeout(this.#closeTimer)
    if (!this.#isOpen) return

    if (this.#focusInPanel && this.hasTriggerTarget) this.triggerTarget.focus(focusOptions)
    topLayer.hide(this.contentTarget)
    topLayer.disable(this.contentTarget)
    this.contentTarget.hidden = true
    this.#showStateOnTrigger()
  }

  // Throwing here would stop every flyout after this one from working.
  #showStateOnTrigger() {
    if (!this.hasTriggerTarget) return

    this.triggerTarget.setAttribute("aria-expanded", String(this.#isOpen))
    this.triggerTarget.dataset.state = this.#isOpen ? "open" : "closed"
  }
}
