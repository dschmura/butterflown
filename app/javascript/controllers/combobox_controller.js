import { Controller } from "@hotwired/stimulus"
import { nextActive } from "keyboard/keyboard_nav"
import * as topLayer from "overlays/top_layer"

// Autocomplete-select behavior. Owns the WAI-ARIA APG combobox + listbox
// contract: the text input is the combobox (keeps DOM focus) and the popup is the
// listbox. Each option already ships as a `role="option"`; navigation is
// `aria-activedescendant`-based — ↑/↓/Home/End move the *active* option without
// moving DOM focus off the input, Enter selects it, Escape closes. Filtering hides
// non-matching options and toggles the empty-state live region.
export default class extends Controller {
  static targets = ["input", "hidden", "panel", "list", "option", "empty", "status"]

  initialize() {
    this._optionId = 0
    this._prepareForMorph = this._prepareForMorph.bind(this)
    this._keepTypedText = this._keepTypedText.bind(this)
    this._redraw = this._redraw.bind(this)
  }

  connect() {
    this._tagOptions()
    this._syncSelected()
    this.element.addEventListener("turbo:before-morph-element", this._prepareForMorph)
    this.element.addEventListener("turbo:before-morph-attribute", this._keepTypedText)
    this.element.addEventListener("turbo:morph-element", this._redraw)
  }

  disconnect() {
    this.element.removeEventListener("turbo:before-morph-element", this._prepareForMorph)
    this.element.removeEventListener("turbo:before-morph-attribute", this._keepTypedText)
    this.element.removeEventListener("turbo:morph-element", this._redraw)
  }

  open() {
    this._showPanel()
    this.filter()
  }

  _showPanel() {
    this.panelTarget.hidden = false
    // No-op unless anchor-positioned (`position: fixed`); top_layer.js refuses the
    // pre-Baseline `absolute` fallback, where promotion would tear the panel off-screen.
    topLayer.enable(this.panelTarget)
    topLayer.show(this.panelTarget)
    this.inputTarget.setAttribute("aria-expanded", "true")
  }

  close() {
    topLayer.hide(this.panelTarget)
    topLayer.disable(this.panelTarget)
    this.panelTarget.hidden = true
    this.inputTarget.setAttribute("aria-expanded", "false")
    this._setActive(null)
    this._showChosenLabel()
  }

  filter() {
    // Choosing an option closes the list and leaves focus in the field, so typing opens it.
    if (this.panelTarget.hidden) this._showPanel()

    const query = this.inputTarget.value.toLowerCase().trim()
    const visible = this.optionTargets.filter(option => {
      const match = option.dataset.comboboxLabel.toLowerCase().includes(query)
      option.hidden = !match
      return match
    })
    const isEmpty = visible.length === 0
    this.emptyTarget.hidden = !isEmpty
    // A listbox whose every option is hidden advertises children it does not have, so
    // it leaves the tree outright; the status message is a sibling and survives (#218).
    this.listTarget.hidden = isEmpty
    this._announceCount(visible.length)
    // Keep the active option valid as the visible set narrows.
    this._setActive(visible[0] || null)
  }

  // What is on offer changed, and the newly active option alone does not say so.
  // Written into a region that was already in the tree; only on a real change, so
  // a keystroke that does not move the count stays silent.
  _announceCount(count) {
    if (!this.hasStatusTarget) return
    const { resultsOneText, resultsOtherText, emptyText } = this.statusTarget.dataset
    const text = count === 0
      ? (emptyText || "")
      : count === 1
        ? (resultsOneText || "")
        : (resultsOtherText || "").replace("%{count}", String(count))
    if (this.statusTarget.textContent !== text) this.statusTarget.textContent = text
  }

  // ↑/↓/Home/End move the active option; Enter selects it; Escape closes. DOM
  // focus stays on the input (combobox pattern), so selection is driven via
  // aria-activedescendant rather than moving focus onto options.
  navigate(event) {
    if (event.key === "Escape") {
      if (event.defaultPrevented || this.panelTarget.hidden) return

      event.preventDefault()
      this.close()
      return
    }

    // An open list that scrolls would be a Tab stop of its own, before the next field.
    if (event.key === "Tab" && !this.panelTarget.hidden) return this.close()

    // The press that picked an option, still held, would send the form.
    if (event.key === "Enter" && event.repeat) return event.preventDefault()

    // Reopen handling runs BEFORE the visible set is computed: after Escape
    // on a zero-match filter the stale option.hidden states would leave
    // `visible` empty, and an early return here locked the keyboard out of
    // ever reopening (only a printable keystroke recovered). open() re-runs
    // filter() against the restored committed label; entry then follows APG —
    // ArrowDown activates the FIRST visible option, ArrowUp the LAST.
    if ((event.key === "ArrowDown" || event.key === "ArrowUp") && this.panelTarget.hidden) {
      event.preventDefault()
      this.open()
      const reopened = this.optionTargets.filter(o => !o.hidden)
      if (!reopened.length) return
      this._setActive(event.key === "ArrowUp" ? reopened[reopened.length - 1] : reopened[0])
      return
    }

    const visible = this.optionTargets.filter(o => !o.hidden)
    if (!visible.length) return

    const current = visible.findIndex(el => el.id === this.activeId)
    let next = null

    switch (event.key) {
      case "ArrowDown":
      case "ArrowUp":
      case "Home":
      case "End":
        next = nextActive(visible, current, event.key)
        break
      case "Enter": {
        const active = visible[current]
        if (active) {
          event.preventDefault()
          active.click()
        }
        return
      }
      default:
        return
    }

    event.preventDefault()
    this._setActive(next)
    next.scrollIntoView({ block: "nearest" })
  }

  select(event) {
    const { comboboxValue, comboboxLabel } = event.currentTarget.dataset
    this.hiddenTarget.value = comboboxValue
    this.inputTarget.value = comboboxLabel
    this._syncSelected()
    // The hidden input is what the form submits, so a form listening for `change`
    // has to hear the selection from it — a programmatic value assignment fires
    // nothing on its own, and every other control in the form would be heard.
    this.hiddenTarget.dispatchEvent(new Event("change", { bubbles: true }))
    this.close()
  }

  closeOnClickOutside({ target }) {
    if (!this.element.contains(target)) this.close()
  }

  // Focus leaving the widget dismisses it (APG combobox). A pointer selection never
  // reaches here: keepFocus cancels the option's mousedown, so the input holds focus
  // until the click lands and select() runs.
  closeOnFocusOut({ relatedTarget }) {
    if (relatedTarget && this.element.contains(relatedTarget)) return
    this.close()
  }

  keepFocus(event) {
    event.preventDefault()
  }

  _prepareForMorph(event) {
    if (!event.detail.newElement) return // removed, not morphed

    if (event.target === this.element) {
      this._openBeforeMorph = !this.panelTarget.hidden
      this._activeBeforeMorph = this.optionTargets.find(o => o.id === this.activeId)?.dataset.comboboxValue
    }
    // The server sends the count empty. Clearing and refilling it would read it out again.
    if (this.hasStatusTarget && event.target === this.statusTarget) event.preventDefault()
  }

  // While the list is open the input holds a search, not the choice the server knows about.
  _keepTypedText(event) {
    if (event.target === this.inputTarget && event.detail.attributeName === "value" && this._openBeforeMorph) {
      event.preventDefault()
    }
  }

  _redraw({ target, detail: { newElement } }) {
    if (target !== this.element) return

    this._tagOptions()
    // A guard can keep a choice the server no longer offers.
    if (!this._chosenOption) {
      this.hiddenTarget.value = newElement.querySelector("[data-combobox-target=hidden]")?.value ?? ""
    }
    this._syncSelected()

    if (this._openBeforeMorph) {
      this._showPanel()
      this.filter()
      const active = this.optionTargets.find(o => !o.hidden && o.dataset.comboboxValue === this._activeBeforeMorph)
      if (active) this._setActive(active)
    } else {
      this.close()
    }
  }

  get _chosenOption() {
    return this.optionTargets.find(o => o.dataset.comboboxValue === this.hiddenTarget.value)
  }

  _showChosenLabel() {
    this.inputTarget.value = this._chosenOption?.dataset.comboboxLabel ?? ""
  }

  // Promote options to stable ids so aria-activedescendant can reference them
  // (the markup ships role="option"; the id contract is applied here).
  // The host element's id is unique per instance; deriving the prefix from it keeps
  // option ids unique across several instances on one page, which aria-activedescendant
  // depends on to point at the right node.
  get _idPrefix() {
    return this.element.id || "combobox"
  }

  _tagOptions() {
    this.optionTargets.forEach(option => {
      if (!option.id) option.id = `${this._idPrefix}-option-${this._optionId++}`
    })
  }

  // Reflect the committed value onto aria-selected (the chosen option, not the
  // keyboard-highlighted one — that's aria-activedescendant).
  _syncSelected() {
    this.optionTargets.forEach(option => {
      option.setAttribute(
        "aria-selected",
        option.dataset.comboboxValue === this.hiddenTarget.value ? "true" : "false"
      )
    })
  }

  // Track the keyboard-highlighted option via aria-activedescendant; DOM focus
  // never leaves the input.
  _setActive(option) {
    this.optionTargets.forEach(other => other.toggleAttribute("data-active", other === option))
    if (option) {
      this.activeId = option.id
      this.inputTarget.setAttribute("aria-activedescendant", option.id)
    } else {
      this.activeId = null
      this.inputTarget.removeAttribute("aria-activedescendant")
    }
  }
}
