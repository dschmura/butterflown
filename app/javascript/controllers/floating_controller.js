import { Controller } from "@hotwired/stimulus"
import * as topLayer from "overlays/top_layer"

// What closes itself on Escape, while it is open.
const OPEN_LAYERS = [
  "[data-floating-open-value=true]",
  "[data-controller~=floating][data-state=open]",
  "[data-menu-open-value=true]",
  "[data-date-picker-target=popover][data-open=true]",
  "[data-timepicker-target=popover][data-open=true]",
  "[data-mega-menu-target=panel]:not([hidden])",
  "[data-navigation-menu-target=content]:not([hidden])",
  "[data-speed-dial-target=panel]:not([hidden])",
  "[data-command-target=panel]:not([hidden])"
].join()

// Behavior for the floating-overlays band. Wave 5a wires popover (click toggle).
// Non-modal: CSS owns positioning; this owns open/close, aria-expanded sync,
// focus return, and Escape / outside-click dismissal. No focus trap (Tab may leave).
export default class extends Controller {
  static targets = ["trigger", "panel", "later"]
  static values = {
    open: { type: Boolean, default: false },
    showDelay: { type: Number, default: 300 },
    hideDelay: { type: Number, default: 150 }
  }

  #mousePressed = false
  #lastUsedKeys = false

  initialize() {
    this.followPanel = this.followPanel.bind(this)
  }

  connect() {
    window.addEventListener("keydown", this.#dismissOnEscape, true)
    document.addEventListener("keydown", this.#closeCardOnEscape, true)
    document.addEventListener("keydown", this.#closeOnEscapeElsewhere, true)
    this.element.addEventListener("turbo:morph-element", this.followPanel)
    this.element.addEventListener("turbo:before-morph-element", this.#keepLoaded)
    this.element.addEventListener("keydown", this.#closeOnEscape)
    document.addEventListener("mousedown", this.#noteMousePress, true)
    document.addEventListener("keydown", this.#noteKeyPress, true)
    this.element.addEventListener("focusout", this.#closeOnFocusOut)
    if (this.openValue) this.open()
    // Turbo's page cache keeps a hover card as it was when its link was followed.
    if (this.element.dataset.state === "open") this.element.dataset.state = "closed"
  }

  disconnect() {
    window.removeEventListener("keydown", this.#dismissOnEscape, true)
    document.removeEventListener("keydown", this.#closeCardOnEscape, true)
    document.removeEventListener("keydown", this.#closeOnEscapeElsewhere, true)
    this.element.removeEventListener("turbo:morph-element", this.followPanel)
    this.element.removeEventListener("turbo:before-morph-element", this.#keepLoaded)
    this.element.removeEventListener("keydown", this.#closeOnEscape)
    document.removeEventListener("mousedown", this.#noteMousePress, true)
    document.removeEventListener("keydown", this.#noteKeyPress, true)
    this.element.removeEventListener("focusout", this.#closeOnFocusOut)
    this.#stopWaiting()
  }

  // A panel arrives closed from a refresh, or open but out of the top layer from Turbo's page cache.
  panelTargetConnected(panel) {
    if (!panel.hidden && !this.openValue) return

    topLayer.disable(panel)
    panel.hidden = true
    this.openValue = false
    if (this.hasTriggerTarget) this.triggerTarget.setAttribute("aria-expanded", "false")
  }

  toggle() {
    this.openValue ? this.close() : this.open()
  }

  open() {
    if (this.openValue) return
    this.openValue = true
    this.panelTarget.hidden = false
    // No-op unless the panel is anchor-positioned (`position: fixed`); top_layer.js
    // refuses anything still on the pre-Baseline `absolute` fallback. The CSS-shown
    // tooltip/hover_card paths below never reach here.
    topLayer.enable(this.panelTarget)
    topLayer.show(this.panelTarget)
    this.triggerTarget.setAttribute("aria-expanded", "true")
    this.panelTarget.focus()
  }

  // The popover's own Escape action calls this with the key event.
  close(event) {
    if (event?.key === "Escape") return this.#closeOnEscape(event)
    if (!this.openValue) return
    this.#hide()
    this.triggerTarget.focus()
  }

  #hide() {
    if (this.panelTarget.contains(document.activeElement)) this.triggerTarget.focus()
    this.openValue = false
    topLayer.hide(this.panelTarget)
    topLayer.disable(this.panelTarget)
    this.panelTarget.hidden = true
    this.triggerTarget.setAttribute("aria-expanded", "false")
  }

  // Also a listener, because Stimulus skips the action for a key pressed in a popover or tooltip inside this one.
  #closeOnEscape = (event) => {
    if (event.key !== "Escape") return
    if (!this.openValue) return this.hoverEscape(event)
    if (event.defaultPrevented || this.#isCovered || this.#hasOpenLayer) return

    event.preventDefault()
    this.close()
  }

  // With focus outside the popover, on something beside it or on nothing, the key never reaches it.
  // Capturing hears it ahead of a flyout around this.
  #closeOnEscapeElsewhere = (event) => {
    if (!this.openValue || this.element.contains(event.target) || this.#isInAnotherLayer(event.target)) return

    this.#closeOnEscape(event)
  }

  // The layer the key was pressed in closes first, unless this popover is in it.
  #isInAnotherLayer(target) {
    const layer = target.closest?.("[role=menu], [data-floating-target=panel], [aria-modal=true], dialog")
    return layer?.checkVisibility() && !layer.contains(this.element)
  }

  // A modal dialog that this element isn't in is on top of it.
  get #isCovered() {
    return [...document.querySelectorAll("dialog:modal")].some((dialog) => !dialog.contains(this.element))
  }

  // The click that closes a dialog on top arrives here once the dialog is gone.
  closeOnClickOutside({ target }) {
    const dialog = target.closest("dialog")
    if (dialog && !dialog.contains(this.element)) return

    if (this.openValue && !this.element.contains(target)) this.#hide()
  }

  // Closing before the mouse button is up can move the page and lose the click, so the click closes it.
  // The browser moves focus before the timeout runs.
  #noteMousePress = () => {
    this.#mousePressed = true
    this.#lastUsedKeys = false
    setTimeout(() => { this.#mousePressed = false })
  }

  #noteKeyPress = () => {
    this.#lastUsedKeys = true
  }

  // A click on plain text focuses what is around the popover, or nothing. It hasn't left the popover.
  #closeOnFocusOut = ({ relatedTarget }) => {
    this.#closeCardOnFocusOut(relatedTarget)
    if (this.#mousePressed || !relatedTarget) return
    if (relatedTarget.contains(this.element) || this.element.contains(relatedTarget)) return

    if (this.openValue && !this.#isCovered) this.#hide()
  }

  // Stimulus skips the card's own focusout action for the button of a popover in the card.
  // With the mouse on the card, the mouse leaving closes it.
  #closeCardOnFocusOut(relatedTarget) {
    if (this.element.dataset.state !== "open" || this.element.contains(relatedTarget)) return

    if (!this.element.matches(":hover")) this.hoverClose()
  }

  // A host may keep the panel open through a refresh and reset what is around it.
  followPanel({ target }) {
    if (target !== this.element || !this.hasPanelTarget || !this.hasTriggerTarget) return

    this.openValue = !this.panelTarget.hidden
    this.triggerTarget.setAttribute("aria-expanded", String(this.openValue))
  }

  // Tooltip (CSS-shown) dismissal — the one thing CSS can't do: dismiss-while-hovered
  // (WCAG 1.4.13). Escape sets data-dismissed (CSS force-hides via group-data-[dismissed]);
  // mouseleave/focusout clear it so the next hover/focus shows it again.
  dismiss() {
    this.element.setAttribute("data-dismissed", "")
  }

  // Capturing on the window hears Escape first: a tooltip is on top of whatever else is open.
  // Only one that is showing takes the key. A popover or hover card has a panel, a tooltip hasn't.
  #dismissOnEscape = (event) => {
    if (event.key !== "Escape" || this.hasPanelTarget || !this.element.matches(":hover, :focus-within")) return
    if ("dismissed" in this.element.dataset || event.defaultPrevented || this.#isCovered) return

    event.preventDefault()
    this.dismiss()
  }

  clearDismissed() {
    this.element.removeAttribute("data-dismissed")
  }

  get #hasOpenLayer() {
    return this.element.querySelector(OPEN_LAYERS)
  }

  // A hover card waits before the mouse opens it, so that it stays shut when the mouse only passes over.
  // The keyboard opens it at once. A click has focus come from the mouse.
  hoverOpen({ type } = {}) {
    if (this.escaping) return
    this.#stopWaiting()
    if (this.element.dataset.state === "open") return
    if (type !== "mouseenter" && !this.#mousePressed) return this.#showCard()

    this.showTimer = setTimeout(() => this.#showCard(), this.showDelayValue)
  }

  #showCard() {
    if (this.hasLaterTarget && !this.#loadedPart) this.#load()
    this.element.dataset.state = "open"
  }

  // The links in a loaded card open the whole page, not the card.
  #load() {
    const content = this.laterTarget.content.cloneNode(true)
    content.querySelector("turbo-frame").setAttribute("target", "_top")
    this.laterTarget.after(content)
  }

  // Found in the page, because Turbo's page cache brings it back without this controller.
  get #loadedPart() {
    return this.laterTarget.nextElementSibling
  }

  // The server sends a card empty, so a refresh would take away what was loaded.
  #keepLoaded = (event) => {
    if (this.hasLaterTarget && event.target === this.#loadedPart && !event.detail.newElement) event.preventDefault()
  }

  #stopWaiting() {
    clearTimeout(this.showTimer)
    clearTimeout(this.hideTimer)
  }

  // Closing waits too, so the pointer can cross the gap from the trigger to the card.
  hoverClose() {
    this.#stopWaiting()
    if (this.element.dataset.state !== "open") return

    this.hideTimer = setTimeout(() => {
      if (this.#hasOpenLayer) return this.hoverClose() // closing would hide that too
      if (!this.#hasFocus) this.element.dataset.state = "closed"
    }, this.hideDelayValue)
  }

  // With focus outside the card, this hears the key ahead of whatever the card is in, which closes next.
  #closeCardOnEscape = (event) => {
    if (event.key === "Escape" && !this.element.contains(event.target)) this.hoverEscape(event)
  }

  hoverEscape(event) {
    clearTimeout(this.showTimer)
    if (this.element.dataset.state !== "open" || event?.defaultPrevented || this.#isCovered) return
    if (this.#hasOpenLayer) return

    event?.preventDefault()
    this.#stopWaiting()
    this.element.dataset.state = "closed"
    if (this.hasPanelTarget && this.panelTarget.contains(document.activeElement)) {
      const focusable = "a[href], button, input, select, textarea, [tabindex]:not([tabindex='-1'])"
      const trigger = Array.from(this.element.querySelectorAll(focusable))
        .find((el) => !this.panelTarget.contains(el))
      // Returning focus to the trigger fires focusin->hoverOpen synchronously; this
      // one-tick guard stops that from re-opening the card we just closed.
      this.escaping = true
      trigger?.focus()
      this.escaping = false
    }
  }

  // Focus put there by the keyboard, or in a text field. A clicked link or button has focus too, but is done with.
  // Firefox has no :focus-visible for a button that gets focus back when Escape closes what the mouse opened.
  get #hasFocus() {
    return this.element.querySelector(this.#lastUsedKeys ? ":focus" : ":focus-visible")
  }
}
