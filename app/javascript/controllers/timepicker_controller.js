import { Controller } from "@hotwired/stimulus"
import * as topLayer from "overlays/top_layer"

export default class extends Controller {
  static targets = ["trigger", "popover", "label", "hidden", "hour", "minute", "ampm"]
  static values = {
    format: { type: String, default: "h24" },
    step:   { type: Number, default: 1 },
    name:   String
  }

  #mousePressed = false

  connect() {
    this.#outsideHandler = (e) => {
      if (!this.element.contains(e.target)) this.close()
    }
    this.element.addEventListener("keydown", this.#closeOnEscape)
    document.addEventListener("keydown", this.#closeOnEscapeElsewhere, true)
    document.addEventListener("mousedown", this.#noteMousePress, true)
    this.element.addEventListener("focusout", this.#closeOnFocusOut)
  }

  disconnect() {
    this.element.removeEventListener("keydown", this.#closeOnEscape)
    document.removeEventListener("keydown", this.#closeOnEscapeElsewhere, true)
    document.removeEventListener("mousedown", this.#noteMousePress, true)
    this.element.removeEventListener("focusout", this.#closeOnFocusOut)
    document.removeEventListener("click", this.#outsideHandler)
  }

  // A panel arrives closed from a refresh, or open but out of the top layer from Turbo's page cache.
  popoverTargetConnected(popover) {
    topLayer.disable(popover)
    popover.dataset.open = "false"
    if (this.hasTriggerTarget) this.triggerTarget.setAttribute("aria-expanded", "false")
  }

  // Read from the page, because a refresh can close the popover.
  get isOpen() {
    return this.popoverTarget.dataset.open === "true"
  }

  // Safari doesn't focus a button on click, and Escape goes to whatever has focus.
  toggle() {
    this.triggerTarget.focus()
    this.isOpen ? this.close() : this.open()
  }

  open() {
    // No-op unless anchor-positioned (`position: fixed`); top_layer.js refuses the
    // pre-Baseline `absolute` fallback, where promotion would tear the panel off-screen.
    this.popoverTarget.dataset.open = "true"
    topLayer.enable(this.popoverTarget)
    topLayer.show(this.popoverTarget)
    this.triggerTarget.setAttribute("aria-expanded", "true")
    document.addEventListener("click", this.#outsideHandler)
  }

  close() {
    topLayer.hide(this.popoverTarget)
    topLayer.disable(this.popoverTarget)
    this.popoverTarget.dataset.open = "false"
    this.triggerTarget.setAttribute("aria-expanded", "false")
    document.removeEventListener("click", this.#outsideHandler)
  }

  // A click on the hint leaves focus on what the picker is in, so this has to hear Escape before that does.
  #closeOnEscapeElsewhere = (event) => {
    if (!this.element.contains(event.target)) this.#closeOnEscape(event)
  }

  #closeOnEscape = (event) => {
    if (event.key !== "Escape" || event.defaultPrevented || !this.isOpen || this.#isCovered) return

    event.preventDefault()
    if (this.popoverTarget.contains(document.activeElement)) this.triggerTarget.focus()
    this.close()
  }

  // Closing before the mouse button is up can move the page and lose the click, so the click closes it.
  // The browser moves focus before the timeout runs.
  #noteMousePress = () => {
    this.#mousePressed = true
    setTimeout(() => { this.#mousePressed = false })
  }

  // A click on plain text focuses what is around the picker, or nothing. It hasn't left the picker.
  #closeOnFocusOut = ({ relatedTarget }) => {
    if (this.#mousePressed || !relatedTarget) return
    if (relatedTarget.contains(this.element) || this.element.contains(relatedTarget)) return

    if (this.isOpen && !this.#isCovered) this.close()
  }

  // A modal dialog that this picker isn't in is on top of it.
  get #isCovered() {
    return [...document.querySelectorAll("dialog:modal")].some((dialog) => !dialog.contains(this.element))
  }

  hourUp()   { this.#stepHour(1) }
  hourDown() { this.#stepHour(-1) }

  minuteUp()   { this.#stepMinute(this.stepValue) }
  minuteDown() { this.#stepMinute(-this.stepValue) }

  // ↑/↓ on the hour and minute spinbuttons, routed through the same methods the ▲/▼
  // steppers call so wrap-around, `step:` and the aria-value* sync cannot diverge
  // between the two paths (#219).
  hourKeydown(e)   { this.#arrowStep(e, () => this.hourUp(), () => this.hourDown()) }
  minuteKeydown(e) { this.#arrowStep(e, () => this.minuteUp(), () => this.minuteDown()) }

  // ↑/↓ on the AM/PM spinbutton toggle it (the role=spinbutton keyboard contract).
  ampmKeydown(e) {
    if (e.key === "ArrowUp" || e.key === "ArrowDown") {
      e.preventDefault()
      this.toggleAmPm()
    }
  }

  toggleAmPm() {
    if (!this.hasAmpmTarget) return
    const current = this.ampmTarget.textContent.trim()
    const next = current === "AM" ? "PM" : "AM"
    this.ampmTarget.textContent = next
    this.ampmTarget.setAttribute("aria-valuetext", next)
    this.#commit()
  }

  hourChanged()   { this.#clampInput(this.hourTarget, 0, this.formatValue === "h12" ? 12 : 23); this.#commit() }
  minuteChanged() { this.#clampInput(this.minuteTarget, 0, 59); this.#commit() }

  #arrowStep(event, up, down) {
    if (event.key === "ArrowUp") { event.preventDefault(); up() }
    else if (event.key === "ArrowDown") { event.preventDefault(); down() }
  }

  #stepHour(delta) {
    const max = this.formatValue === "h12" ? 12 : 23
    let val = parseInt(this.hourTarget.value || "0", 10) + delta
    if (val > max) val = 0
    if (val < 0)   val = max
    this.hourTarget.value = String(val).padStart(2, "0")
    this.#syncSpinbutton(this.hourTarget)
    this.#commit()
  }

  #stepMinute(delta) {
    let val = parseInt(this.minuteTarget.value || "0", 10) + delta
    if (val > 59) val = 0
    if (val < 0)  val = 59
    this.minuteTarget.value = String(val).padStart(2, "0")
    this.#syncSpinbutton(this.minuteTarget)
    this.#commit()
  }

  #clampInput(input, min, max) {
    let val = parseInt(input.value || "0", 10)
    if (isNaN(val)) val = min
    val = Math.min(max, Math.max(min, val))
    input.value = String(val).padStart(2, "0")
    this.#syncSpinbutton(input)
  }

  // Mirror the field's numeric value onto the role=spinbutton aria-value* contract so
  // screen readers announce the current value, not stale markup.
  #syncSpinbutton(input) {
    const display = input.value.padStart(2, "0")
    input.setAttribute("aria-valuenow", parseInt(display, 10))
    input.setAttribute("aria-valuetext", display)
  }

  #commit() {
    const h = this.hourTarget.value.padStart(2, "0")
    const m = this.minuteTarget.value.padStart(2, "0")
    const ampm = this.hasAmpmTarget ? ` ${this.ampmTarget.textContent.trim()}` : ""
    const display = `${h}:${m}${ampm}`
    const hidden  = `${h}:${m}`

    this.labelTarget.textContent = display
    this.triggerTarget.setAttribute("aria-label", `${this.nameValue}, ${display}`)
    if (this.hasHiddenTarget) this.hiddenTarget.value = hidden

    this.element.dispatchEvent(new CustomEvent("timepicker:change", {
      detail: { time: hidden },
      bubbles: true
    }))
  }

  #outsideHandler = null
}
