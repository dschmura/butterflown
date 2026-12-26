import { Controller } from "@hotwired/stimulus"
import * as topLayer from "overlays/top_layer"

// Month names for the `long` format, taken from the browser's own locale data so
// a typed "September 3, 2026" parses without shipping a table.
const MONTH_NAMES = Array.from({ length: 12 }, (_, i) =>
  new Date(2000, i, 1).toLocaleDateString("default", { month: "long" }).toLowerCase()
)

export default class extends Controller {
  static targets = ["trigger", "popover", "hidden", "input", "error"]
  static values = { invalidMessage: String, rangeMessage: String }

  #mousePressed = false

  connect() {
    document.addEventListener("reset", this.#followReset)
    this.element.addEventListener("turbo:before-morph-element", this.#keepUnsaved)
    document.addEventListener("turbo:submit-start", this.#noteSending)
    document.addEventListener("turbo:submit-end", this.#handBackAfterSave)
    this.#outsideHandler = (e) => {
      if (!this.element.contains(e.target)) this.close()
    }
    this.element.addEventListener("turbo:morph-element", this.#pressAfterMorph)
    document.addEventListener("keydown", this.#closeOnEscapeElsewhere, true)
    document.addEventListener("mousedown", this.#noteMousePress, true)
    this.element.addEventListener("focusout", this.#closeOnFocusOut)
  }

  disconnect() {
    this.element.removeEventListener("turbo:morph-element", this.#pressAfterMorph)
    document.removeEventListener("keydown", this.#closeOnEscapeElsewhere, true)
    document.removeEventListener("mousedown", this.#noteMousePress, true)
    this.element.removeEventListener("focusout", this.#closeOnFocusOut)
    document.removeEventListener("click", this.#outsideHandler)
    document.removeEventListener("reset", this.#followReset)
    this.element.removeEventListener("turbo:before-morph-element", this.#keepUnsaved)
    document.removeEventListener("turbo:submit-start", this.#noteSending)
    document.removeEventListener("turbo:submit-end", this.#handBackAfterSave)
  }

  // From the page Back returns to, the date typed there. The text then goes back to that one too.
  initialize() {
    this.#serverStored = this.hasHiddenTarget ? this.hiddenTarget.value : this.#calendar?.dataset.calendarSelectedValue ?? ""
    if (this.hasInputTarget) this.inputTarget.defaultValue = this.inputTarget.value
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
    this.#calendar?.setAttribute("data-calendar-month-value", `${this.#openingDate.slice(0, 7)}-01`)

    // No-op unless the panel is anchor-positioned (`position: fixed`); top_layer.js
    // refuses anything still on the pre-Baseline `absolute` fallback.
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

  // Escape inside the popover (or any explicit dismissal) closes AND returns focus to
  // the trigger so keyboard users are never stranded in a hidden subtree (APG dialog).
  closeAndFocus(event) {
    if (event) event.preventDefault()
    this.close()
    this.triggerTarget.focus()
  }

  // Escape on the trigger or in the field while open closes the popover in place.
  triggerKeydown(event) {
    if (event.key === "Escape" && this.isOpen) {
      event.preventDefault()
      this.close()
    }
  }

  // A click on the hint leaves focus on what the picker is in, so this has to hear Escape before that does.
  #closeOnEscapeElsewhere = (event) => {
    if (event.defaultPrevented || this.element.contains(event.target) || this.#isCovered) return

    this.triggerKeydown(event)
  }

  // A modal dialog that this picker isn't in is on top of it.
  get #isCovered() {
    return [...document.querySelectorAll("dialog:modal")].some((dialog) => !dialog.contains(this.element))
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

  // --- the typed path ------------------------------------------------------

  // Enter commits without submitting the surrounding form: a date field inside a
  // filter form should apply the date, not send the form on the first Enter.
  commitOnEnter(event) {
    if (event.key !== "Enter") return
    event.preventDefault()
    this.commit()
  }

  // Parse, bound-check, then write back. Three outcomes and each is explicit:
  // empty clears, a good date is stored AND normalised into the box, and a bad one
  // leaves the text alone for correction while changing nothing that was stored —
  // silently reverting someone's typing is how a field loses trust.
  commit() {
    const raw = this.inputTarget.value.trim()

    if (raw === "") {
      this.#setHidden("")
      this.#clearError()
      return
    }

    const date = this.#parse(raw)
    if (!date) return this.#showError(this.invalidMessageValue)
    if (!this.#withinBounds(date)) return this.#showError(this.rangeMessageValue)

    const iso = this.#iso(date)
    this.#setHidden(iso)
    this.inputTarget.value = this.#format(date)
    this.#clearError()
  }

  dateSelected(event) {
    const iso = event.detail.date
    const [year, month, day] = iso.split("-").map(Number)

    this.#setHidden(iso)
    if (this.hasInputTarget) this.inputTarget.value = this.#format(new Date(year, month - 1, day))
    this.#clearError()
    this.closeAndFocus()
  }

  // --- internals -----------------------------------------------------------

  // Tried in order, and ISO is always accepted whatever `format:` says: it is
  // unambiguous and it is what the hidden input already stores, so a value copied
  // out of the DOM can be pasted back in.
  #parse(raw) {
    const iso = raw.match(/^(\d{4})-(\d{1,2})-(\d{1,2})$/)
    if (iso) return this.#build(+iso[1], +iso[2], +iso[3])

    const slashed = raw.match(/^(\d{1,2})\/(\d{1,2})\/(\d{4})$/)
    if (slashed) return this.#build(+slashed[3], +slashed[1], +slashed[2])

    const long = raw.match(/^([A-Za-z]+)\s+(\d{1,2}),?\s+(\d{4})$/)
    if (long) {
      const month = MONTH_NAMES.indexOf(long[1].toLowerCase())
      if (month >= 0) return this.#build(+long[3], month + 1, +long[2])
    }

    return null
  }

  // Rejects a well-shaped date that does not exist: "2026-02-31" parses as three
  // numbers and would otherwise roll forward into March without complaint.
  #build(year, month, day) {
    const date = new Date(year, month - 1, day)
    const real = date.getFullYear() === year && date.getMonth() === month - 1 && date.getDate() === day
    return real ? date : null
  }

  #withinBounds(date) {
    const iso = this.#iso(date)
    const { datePickerMin: min, datePickerMax: max } = this.inputTarget.dataset
    if (min && iso < min) return false
    if (max && iso > max) return false
    return true
  }

  // Local parts, never toISOString(): that converts to UTC, which shifts the date
  // by a day for anyone west of Greenwich.
  #iso(date) {
    const pad = (n) => String(n).padStart(2, "0")
    return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}`
  }

  #format(date) {
    switch (this.inputTarget.dataset.datePickerFormat) {
      case "iso":
        return this.#iso(date)
      case "short":
        return `${date.getMonth() + 1}/${date.getDate()}/${date.getFullYear()}`
      default:
        return date.toLocaleDateString("default", { month: "long", day: "numeric", year: "numeric" })
    }
  }

  #setHidden(iso) {
    if (this.hasHiddenTarget) this.hiddenTarget.value = iso
    this.#pressDay(iso)
  }

  // "" when the field is empty, null when a nameless field holds text we can't read or allow.
  get #storedDate() {
    if (this.hasHiddenTarget) return this.hiddenTarget.value.slice(0, 10)
    if (!this.hasInputTarget) return null

    const text = this.inputTarget.value.trim()
    const date = text && this.#parse(text)
    if (date && this.#withinBounds(date)) return this.#iso(date)
    return text ? null : ""
  }

  get #openingDate() {
    return (this.#storedDate ?? this.#calendar?.dataset.calendarSelectedValue) || this.#nearestAllowedDate
  }

  get #nearestAllowedDate() {
    const today = this.#iso(new Date())
    const { datePickerMin: min, datePickerMax: max } = this.hasInputTarget ? this.inputTarget.dataset : {}
    const from = min > today ? min : today
    return max < from ? max : from
  }

  // The calendar can't see the field, so it is told which day to press.
  #pressDay(iso) {
    this.#calendar?.setAttribute("data-calendar-selected-value", iso)
  }

  get #calendar() {
    return this.popoverTarget.querySelector("[data-controller~=calendar]")
  }

  // The value attribute holds what the server wrote, whatever has been typed since.
  #keepUnsaved = (event) => {
    if (event.target === this.element && event.detail.newElement) this.#compareWith(event.detail.newElement)
    // Written again, the error would be announced again.
    if (this.#unsaved && this.hasErrorTarget && event.target === this.errorTarget) event.preventDefault()
  }

  // A refused form comes back showing what it sent, which the server hasn't kept: that stays unsaved.
  #compareWith(newElement) {
    const shown = this.#shownIn(newElement)
    const saved = { text: this.hasInputTarget ? this.inputTarget.defaultValue : undefined, stored: this.#serverStored }
    const isRefused = shown.stored.slice(0, 10) === this.#refused?.slice(0, 10)

    this.#unsaved = this.#readUnsaved(isRefused ? shown : saved)
    this.#savedBefore = isRefused ? saved : null
  }

  #shownIn(element) {
    const fromServer = element.querySelector("[data-controller~=calendar]")?.dataset.calendarSelectedValue
    return {
      text: element.querySelector("[data-date-picker-target=input]")?.defaultValue,
      stored: element.querySelector("[data-date-picker-target=hidden]")?.value ?? fromServer ?? ""
    }
  }

  #readUnsaved(known) {
    if (!this.hasInputTarget || this.inputTarget.value === known.text) return null

    const { value: text, selectionStart, selectionEnd } = this.inputTarget
    const stored = this.hasHiddenTarget && this.hiddenTarget.value !== known.stored ? this.hiddenTarget.value : null
    return { text, stored, selection: [selectionStart, selectionEnd], rejected: this.inputTarget.getAttribute("aria-invalid") === "true" }
  }

  // Until the server has the date itself, or no longer allows it.
  #stillUnsaved({ text, rejected }, serverDate) {
    const date = this.#parse(text)
    return rejected || !date || (this.#iso(date) !== serverDate && this.#withinBounds(date))
  }

  #restoreUnsaved({ text, stored, selection, rejected }) {
    this.inputTarget.value = text
    if (document.activeElement === this.inputTarget) this.inputTarget.setSelectionRange(...selection)
    this.inputTarget.setAttribute("aria-invalid", String(rejected))
    if (stored !== null && this.hasHiddenTarget) this.hiddenTarget.value = stored
  }

  // What the form has sent is the server's to keep, change or clear. A date typed or picked meanwhile is not.
  #noteSending = ({ target }) => {
    if (this.hasInputTarget && this.inputTarget.form === target) this.#sent = this.#entered
  }

  #handBackAfterSave = ({ target, detail: { success } }) => {
    if (!this.hasInputTarget || this.inputTarget.form !== target) return

    const { text, stored } = this.#sent ?? this.#entered
    this.#refused = success ? null : stored ?? this.#serverStored
    if (!success) return

    this.inputTarget.defaultValue = text
    this.#serverStored = stored ?? this.#serverStored
  }

  get #entered() {
    return { text: this.inputTarget.value, stored: this.hasHiddenTarget ? this.hiddenTarget.value : this.#storedDate }
  }

  // Text the script can't read leaves the server's day pressed.
  #pressAfterMorph = ({ target, detail: { newElement } }) => {
    if (target !== this.element) return

    const fromServer = newElement.querySelector("[data-controller~=calendar]")?.dataset.calendarSelectedValue
    const { text, stored } = this.#savedBefore ?? this.#shownIn(newElement)
    this.#serverStored = stored
    this.#refused = null
    if (text !== undefined && this.hasInputTarget) this.#setSavedText(text)
    if (this.#unsaved) {
      if (this.#stillUnsaved(this.#unsaved, fromServer)) this.#restoreUnsaved(this.#unsaved)
      else this.#clearError()
    }
    this.#pressDay(this.#storedDate ?? fromServer ?? "")
  }

  // A field that arrived with the refresh would show its new default instead of its own text.
  #setSavedText(text) {
    const { value } = this.inputTarget
    this.inputTarget.defaultValue = text
    if (this.inputTarget.value !== value) this.inputTarget.value = value
  }

  // The browser resets the text, but never a hidden field. It does so after this event, unless stopped.
  #followReset = (event) => {
    if (!this.hasInputTarget || event.target !== this.inputTarget.form) return

    setTimeout(() => {
      if (event.defaultPrevented) return

      if (this.hasHiddenTarget) this.hiddenTarget.value = this.#serverStored
      this.#pressDay(this.#serverStored.slice(0, 10))
      this.#clearError()
    })
  }

  #showError(message) {
    this.inputTarget.setAttribute("aria-invalid", "true")
    if (this.hasErrorTarget) this.errorTarget.textContent = message
  }

  #clearError() {
    this.inputTarget.setAttribute("aria-invalid", "false")
    if (this.hasErrorTarget) this.errorTarget.textContent = ""
  }

  #outsideHandler = null
  #serverStored = ""
  #sent = null
  #refused = null
  #savedBefore = null
  #unsaved = null
}
