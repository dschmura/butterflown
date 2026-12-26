import { Controller } from "@hotwired/stimulus"

// Month-grid calendar. Paging (prev/next) rebuilds the visible grid in place;
// arrow-key navigation moves focus across day buttons via a roving tabindex
// (APG date-grid pattern: exactly one button is tabbable, the rest are reached
// with the keyboard and become tabbable as focus moves).
export default class extends Controller {
  static targets = ["monthLabel", "grid"]
  static values = { month: String, min: String, max: String, weekStart: Number, selected: String }

  initialize() {
    this.#serverMonth = this.monthValue
    this.#serverDate = this.selectedValue
  }

  connect() {
    this.element.addEventListener("turbo:before-morph-element", this.#remember)
    this.element.addEventListener("turbo:morph-element", this.#redraw)
    document.addEventListener("turbo:submit-start", this.#noteSending)
    document.addEventListener("turbo:submit-end", this.#handBackAfterSave)
  }

  disconnect() {
    this.element.removeEventListener("turbo:before-morph-element", this.#remember)
    this.element.removeEventListener("turbo:morph-element", this.#redraw)
    document.removeEventListener("turbo:submit-start", this.#noteSending)
    document.removeEventListener("turbo:submit-end", this.#handBackAfterSave)
  }

  selectDay({ params: { date } }) {
    const selected = date
    this.selectedValue = selected

    this.#dayButtons().forEach(btn => {
      const isSelected = btn.dataset.calendarDateParam === selected
      btn.dataset.state = isSelected ? "on" : "off"
      btn.setAttribute("aria-pressed", String(isSelected))
      const cell = btn.closest("[role=gridcell]")
      if (cell) cell.setAttribute("aria-selected", String(isSelected))
    })

    this.#setRovingTo(this.#dayButtons().find(b => b.dataset.calendarDateParam === selected))

    if (this.#field) this.#field.value = selected

    this.element.dispatchEvent(new CustomEvent("calendar:change", {
      detail: { date: selected },
      bubbles: true
    }))
  }

  // ←/→ day, ↑/↓ week, Home/End row ends, PageUp/PageDown month.
  navigate(event) {
    const buttons = this.#dayButtons()
    const current = event.target.closest("button[data-calendar-date-param]")
    if (!current) return
    const i = buttons.indexOf(current)
    if (i === -1) return

    let next = null
    let days = 0
    switch (event.key) {
      case "ArrowLeft":  days = -1; break
      case "ArrowRight": days = 1; break
      case "ArrowUp":    days = -7; break
      case "ArrowDown":  days = 7; break
      case "Home":       next = this.#allowedInRow(buttons, i).at(0); break
      case "End":        next = this.#allowedInRow(buttons, i).at(-1); break
      case "PageUp":     if (this.#monthAllowed(-1)) { this.prevMonth(); this.#focusFirst() } event.preventDefault(); return
      case "PageDown":   if (this.#monthAllowed(1)) { this.nextMonth(); this.#focusFirst() } event.preventDefault(); return
      default: return
    }
    // Arrows address a DATE, not a grid index: a target past the grid's edge
    // lives in the adjacent month, so page there and land on that date (APG
    // date-grid: arrow navigation crosses month boundaries). Only min/max stop it.
    if (days) {
      const date = this.#addDays(current.dataset.calendarDateParam, days)
      next = this.#allowed(date) ? this.#buttonFor(date) : current
    }

    if (next) {
      event.preventDefault()
      this.#setRovingTo(next)
      next.focus()
    }
  }

  prevMonth() {
    this.#shiftMonth(-1)
  }

  nextMonth() {
    this.#shiftMonth(1)
  }

  // A morph puts the server's month back in the attributes and in the days, but not in step.
  // The month the visitor turned to and the date they picked stay; otherwise the server's show.
  #remember = ({ target, detail: { newElement } }) => {
    if (target !== this.element) return

    this.#monthBeforeMorph = this.monthValue
    const date = this.#field?.value
    // A refused form comes back showing what it sent, which the server hasn't kept.
    this.#isRefused = (newElement?.dataset.calendarSelectedValue ?? "") === this.#refusedDate
    this.#pickedDate = date === (this.#isRefused ? this.#refusedDate : this.#serverDate) ? null : date
  }

  #redraw = ({ target, detail: { newElement } }) => {
    if (target !== this.element) return

    const turned = this.#monthBeforeMorph !== this.#serverMonth
    this.#serverMonth = newElement.dataset.calendarMonthValue
    this.monthValue = turned ? this.#monthBeforeMorph : this.#serverMonth
    if (!this.#isRefused) this.#serverDate = newElement.dataset.calendarSelectedValue ?? ""
    this.#refusedDate = null
    if (this.#field) {
      if (this.#pickedDate && this.#allowed(this.#pickedDate)) this.#field.value = this.#pickedDate
      // What the form would send wins, so the pressed day can't contradict it.
      this.selectedValue = this.#field.value
    }
    // After the whole morph, when a date picker around this calendar has set its date too.
    queueMicrotask(() => this.#render(this.monthValue))
  }

  // What the form has sent is the server's to keep, change or clear. A date picked meanwhile is not.
  #noteSending = ({ target }) => {
    if (this.#field?.form === target) this.#sentDate = this.#field.value
  }

  #handBackAfterSave = ({ target, detail: { success } }) => {
    if (this.#field?.form !== target) return

    const sent = this.#sentDate ?? this.#field.value
    if (success) this.#serverDate = sent
    this.#refusedDate = success ? null : sent
  }

  get #field() {
    return this.element.querySelector("input[type=hidden]")
  }

  #shiftMonth(delta) {
    const [year, month] = this.monthValue.split("-").map(Number)
    const d = new Date(year, month - 1 + delta, 1)
    this.monthValue = `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-01`
    // Stimulus delivers monthValueChanged on a MutationObserver tick — after
    // this call returns. Keyboard paging needs the new grid NOW so it can
    // focus a day on it; render synchronously (the observer's re-render is
    // idempotent).
    this.#render(this.monthValue)
  }

  monthValueChanged(value) {
    this.#render(value)
  }

  selectedValueChanged() {
    this.#render(this.monthValue)
  }

  #render(value) {
    if (!value) return
    const [year, month] = value.split("-").map(Number)
    const date = new Date(year, month - 1, 1)

    this.monthLabelTarget.textContent = date.toLocaleString("default", {
      month: "long",
      year: "numeric"
    })
    // Keep the grid's accessible name in sync with the visible month.
    this.gridTarget.setAttribute("aria-label", this.monthLabelTarget.textContent)

    this.#rebuildGrid(year, month)
  }

  #rebuildGrid(year, month) {
    const selected = this.selectedValue || null
    const today = new Date()
    const todayIso = this.#iso(today)

    const first = new Date(year, month - 1, 1)
    const startOffset = (first.getDay() - this.weekStartValue + 7) % 7

    const buttons = this.#dayButtons()
    const start = new Date(first)
    start.setDate(start.getDate() - startOffset)

    // The tab stop is the focused day, else selected, else today, else the first in the month.
    // A disabled day never holds it.
    const focused = buttons.includes(document.activeElement) ? document.activeElement : null
    let rovingSet = false
    buttons.forEach((btn, i) => {
      const d = new Date(start)
      d.setDate(d.getDate() + i)
      const iso = this.#iso(d)

      btn.dataset.calendarDateParam = iso
      btn.setAttribute("aria-label", d.toLocaleDateString("default", { month: "long", day: "numeric", year: "numeric" }))
      btn.textContent = String(d.getDate())
      btn.disabled = !this.#allowed(iso)

      const isSelected = iso === selected
      const isToday = iso === todayIso
      const isOutside = d.getMonth() + 1 !== month

      btn.dataset.state = isSelected ? "on" : "off"
      btn.setAttribute("aria-pressed", String(isSelected))
      btn.dataset.today = String(isToday)
      btn.dataset.outside = String(isOutside)
      if (isToday) btn.setAttribute("aria-current", "date")
      else btn.removeAttribute("aria-current")

      const cell = btn.closest("[role=gridcell]")
      if (cell) cell.setAttribute("aria-selected", String(isSelected))

      const tabbable = !btn.disabled && (focused ? btn === focused : (isSelected || (!selected && isToday)))
      btn.tabIndex = tabbable ? 0 : -1
      if (tabbable) rovingSet = true
    })

    if (!rovingSet) {
      const allowed = this.#firstAllowed()
      if (allowed) allowed.tabIndex = 0
    }
    if (focused?.disabled) (this.#firstAllowed() ?? this.#buttonToAllowedDays())?.focus()
  }

  #setRovingTo(button) {
    if (!button) return
    this.#dayButtons().forEach(b => { b.tabIndex = -1 })
    button.tabIndex = 0
  }

  #focusFirst() {
    const target = this.#firstAllowed()
    if (target) { this.#setRovingTo(target); target.focus() }
  }

  #firstAllowed() {
    const allowed = this.#dayButtons().filter(b => !b.disabled)
    return allowed.find(b => b.dataset.outside === "false") || allowed[0]
  }

  #buttonToAllowedDays() {
    const action = this.minValue > this.monthValue ? "nextMonth" : "prevMonth"
    return this.element.querySelector(`[data-action~='click->calendar#${action}']`)
  }

  #allowedInRow(buttons, i) {
    const start = i - (i % 7)
    return buttons.slice(start, start + 7).filter(b => !b.disabled)
  }

  // ISO dates compare correctly as text.
  #allowed(iso) {
    return (!this.minValue || iso >= this.minValue) && (!this.maxValue || iso <= this.maxValue)
  }

  // Whether the month `delta` away has a day to land on.
  #monthAllowed(delta) {
    const [year, month] = this.monthValue.split("-").map(Number)
    const first = this.#iso(new Date(year, month - 1 + delta, 1))
    const last = this.#iso(new Date(year, month + delta, 0))
    return (!this.minValue || last >= this.minValue) && (!this.maxValue || first <= this.maxValue)
  }

  // The button showing `iso`, paging to the adjacent month first when the date
  // lies outside the rendered grid — an arrow never needs more than one page.
  #buttonFor(iso) {
    const find = () => this.#dayButtons().find(b => b.dataset.calendarDateParam === iso)
    const hit = find()
    if (hit) return hit
    this.#shiftMonth(iso < this.monthValue ? -1 : 1)
    return find() || null
  }

  #addDays(iso, days) {
    const [y, m, d] = iso.split("-").map(Number)
    return this.#iso(new Date(y, m - 1, d + days))
  }

  #dayButtons() {
    return Array.from(this.gridTarget.querySelectorAll("button[data-calendar-date-param]"))
  }

  #iso(d) {
    return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`
  }

  #serverMonth = null
  #serverDate = ""
  #sentDate = null
  #refusedDate = null
  #isRefused = false
  #pickedDate = null
  #monthBeforeMorph = null
}
