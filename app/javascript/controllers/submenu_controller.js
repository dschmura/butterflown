import { Controller } from "@hotwired/stimulus"
import { TypeAhead, nextActive } from "keyboard/keyboard_nav"
import * as topLayer from "overlays/top_layer"

// Nested menu inside a `menu` controller. Deliberately a DISTINCT identifier: the
// sub-trigger has to be `data-menu-target="item"` so it stays in the parent's arrow-key
// rotation, while also being this controller's trigger. Two identifiers, one element,
// no target collision.
//
// Keyboard model is the WAI-ARIA APG submenu pattern — ArrowRight/Enter opens and moves
// focus in, ArrowLeft/Escape closes and returns focus to the sub-trigger. Escape is not
// propagated, so it closes only this layer and leaves the parent menu standing.
export default class extends Controller {
  static targets = ["trigger", "panel", "item"]
  static values = { open: { type: Boolean, default: false } }

  connect() {
    document.addEventListener("focusin", this.#closeForAnotherItem)
    this._typeAhead = new TypeAhead()
  }

  disconnect() {
    document.removeEventListener("focusin", this.#closeForAnotherItem)
    this._typeAhead.cancel()
    if (this.closeTimer) clearTimeout(this.closeTimer)
  }

  // A panel arrives closed from a refresh, or open but out of the top layer from Turbo's page cache.
  panelTargetConnected(panel) {
    topLayer.disable(panel)
    panel.hidden = true
    this.openValue = false
    if (this.hasTriggerTarget) this.triggerTarget.setAttribute("aria-expanded", "false")
  }

  toggle(event) {
    event.preventDefault()
    this.openValue ? this.close() : this.open({ focus: false })
  }

  open({ focus = false } = {}) {
    if (this.closeTimer) {
      clearTimeout(this.closeTimer)
      this.closeTimer = null
    }
    if (!this.openValue) {
      this.openValue = true
      this.panelTarget.hidden = false
      // Placement is anchor positioning, so the panel is already viewport-positioned and
      // promotion changes paint order only.
      topLayer.enable(this.panelTarget)
      topLayer.show(this.panelTarget)
      this.triggerTarget.setAttribute("aria-expanded", "true")
    }
    if (focus) this.focusItem(this.enabledItems[0])
  }

  close({ restoreFocus = false } = {}) {
    if (!this.openValue) return
    this.openValue = false
    topLayer.hide(this.panelTarget)
    topLayer.disable(this.panelTarget)
    this.panelTarget.hidden = true
    this.triggerTarget.setAttribute("aria-expanded", "false")
    if (restoreFocus) this.triggerTarget.focus()
  }

  // The parent menu closing is not a dismissal the user aimed at this layer, so focus
  // stays wherever the parent puts it.
  forceClose() {
    this.close({ restoreFocus: false })
  }

  // The mouse can open this while focus is elsewhere in the parent menu, and stay on it.
  #closeForAnotherItem = ({ target }) => {
    if (this.element.contains(target)) return

    if (this.element.closest("[role=menu]")?.contains(target)) this.close()
  }

  // Hovering away closes after a beat so the pointer can cross the gap between the
  // sub-trigger and its panel without the submenu vanishing.
  scheduleClose() {
    this.closeTimer = setTimeout(() => this.close(), 150)
  }

  triggerKeydown(event) {
    switch (event.key) {
      case "ArrowRight":
      case "Enter":
      case " ":
        event.preventDefault()
        event.stopPropagation()
        this.open({ focus: true })
        break
    }
  }

  navigate(event) {
    const items = this.enabledItems
    if (!items.length) return
    const current = items.indexOf(document.activeElement)

    switch (event.key) {
      case "ArrowDown":
      case "ArrowUp":
      case "Home":
      case "End":
        event.preventDefault()
        event.stopPropagation()
        this.focusItem(nextActive(items, current, event.key))
        break
      case "ArrowLeft":
      case "Escape":
        if (event.defaultPrevented) return // a tooltip on top took it
        // Stop here so the parent menu keeps its own Escape handling for its own layer.
        event.preventDefault()
        event.stopPropagation()
        this.close({ restoreFocus: true })
        break
      case "Enter":
      case " ":
        break
      default:
        if (event.key.length === 1 && !event.ctrlKey && !event.metaKey && !event.altKey) {
          event.stopPropagation()
          this.typeAhead(event.key)
        }
    }
  }

  typeAhead(char) {
    this._typeAhead.push(char)

    const items = this.enabledItems
    this.focusItem(items[this._typeAhead.match(items, Math.max(0, items.indexOf(document.activeElement)))])
  }

  activate(event) {
    if (event.currentTarget.getAttribute("aria-disabled") === "true") {
      event.preventDefault()
      return
    }
    this.close()
    this.#parentMenu?.close()
  }

  get #parentMenu() {
    const element = this.element.closest("[data-controller~='menu']")
    return element && this.application.getControllerForElementAndIdentifier(element, "menu")
  }

  get enabledItems() {
    return this.itemTargets.filter((el) => el.getAttribute("aria-disabled") !== "true")
  }

  focusItem(item) {
    if (!item) return
    this.itemTargets.forEach((el) => el.setAttribute("tabindex", el === item ? "0" : "-1"))
    item.focus()
  }
}
