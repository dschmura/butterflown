import { Controller } from "@hotwired/stimulus"
import { TypeAhead } from "keyboard/keyboard_nav"
import * as topLayer from "overlays/top_layer"

// Behavior for the menu-pattern band. dropdown_menu is the exemplar/home; context_menu
// and menubar reuse this via EXTRA_STIMULUS. CSS owns positioning (anchor positioning);
// this owns the WAI-ARIA APG menu-button contract: open/close + aria-expanded sync,
// roving-tabindex item navigation (arrows / Home / End / type-ahead, skipping
// aria-disabled), and Escape / Tab / outside-click dismissal with focus restoration.
// Activation is native, apart from Space on a link: each item is a <button>/<a>, so
// Enter/Space/click fire its own action — `activate` only blocks disabled items and closes the menu.
export default class extends Controller {
  static targets = ["trigger", "menu", "item"]
  static values = { open: { type: Boolean, default: false } }

  initialize() {
    this.followPanel = this.followPanel.bind(this)
  }

  connect() {
    document.addEventListener("keydown", this.#closeOnEscapeElsewhere, true)
    this.element.addEventListener("turbo:morph-element", this.followPanel)
    this._typeAhead = new TypeAhead()
  }

  disconnect() {
    document.removeEventListener("keydown", this.#closeOnEscapeElsewhere, true)
    this.element.removeEventListener("turbo:morph-element", this.followPanel)
    this._typeAhead.cancel()
  }

  // A panel arrives closed from a refresh, or open but out of the top layer from Turbo's page cache.
  menuTargetConnected(menu) {
    topLayer.disable(menu)
    menu.hidden = true
    this.openValue = false
    if (this.hasTriggerTarget) this.triggerTarget.setAttribute("aria-expanded", "false")
  }

  // A host may keep the panel open through a refresh and reset what is around it.
  followPanel({ target }) {
    if (target !== this.element || !this.hasMenuTarget || !this.hasTriggerTarget) return

    this.openValue = !this.menuTarget.hidden
    this.triggerTarget.setAttribute("aria-expanded", String(this.openValue))
  }

  // --- open / close -------------------------------------------------------

  toggle(event) {
    if (event) event.preventDefault()
    this.openValue ? this.close() : this.open()
  }

  // Trigger keydown: Enter / Space / ArrowDown open and focus the first item;
  // ArrowUp opens and focuses the last.
  triggerKeydown(event) {
    if (["Enter", " ", "ArrowDown"].includes(event.key)) {
      event.preventDefault()
      this.open()
    } else if (event.key === "ArrowUp") {
      event.preventDefault()
      this.open({ focus: "last" })
    }
  }

  open({ focus = "first" } = {}) {
    if (this.openValue) return
    this.openValue = true
    this.menuTarget.hidden = false
    // Safe here because placement is CSS anchor positioning (already `position: fixed`
    // against the viewport), so the top layer changes paint order only.
    topLayer.enable(this.menuTarget)
    topLayer.show(this.menuTarget)
    this.triggerTarget.setAttribute("aria-expanded", "true")
    focus === "last" ? this.focusLast() : this.focusFirst()
  }

  close({ restoreFocus = true } = {}) {
    if (!this.openValue) return
    this.openValue = false
    // A submenu is its own controller, so it does not close just because this one did.
    // Left alone it stays popover-open with aria-expanded="true" and reappears already
    // expanded the next time this menu opens.
    this.#closeSubmenus()
    topLayer.hide(this.menuTarget)
    topLayer.disable(this.menuTarget)
    this.menuTarget.hidden = true
    this.triggerTarget.setAttribute("aria-expanded", "false")
    if (restoreFocus) this.triggerTarget.focus()
  }

  #closeSubmenus() {
    this.element.querySelectorAll("[data-controller~='submenu']")
      .forEach((el) => el.dispatchEvent(new CustomEvent("menu:close")))
  }

  closeOnClickOutside(event) {
    if (this.openValue && !this.element.contains(event.target)) {
      this.close({ restoreFocus: false })
    }
  }

  // With focus outside the menu, on its trigger or on nothing, the key never reaches it.
  // Capturing hears it ahead of a flyout around this.
  #closeOnEscapeElsewhere = (event) => {
    if (event.key !== "Escape" || event.defaultPrevented || !this.openValue) return
    if (this.menuTarget.contains(event.target) || this.#isCovered || this.#isInAnotherLayer(event.target)) return

    event.preventDefault()
    this.#closeTopLayer()
  }

  #closeTopLayer() {
    const submenu = this.element.querySelector("[data-submenu-open-value=true]")
    if (!submenu) return this.close()

    this.#closeSubmenus()
    if (this.menuTarget.contains(document.activeElement)) return

    this.focusItem(this.itemTargets.find((item) => submenu.contains(item)))
  }

  // The layer the key was pressed in closes first, unless this menu is in it.
  #isInAnotherLayer(target) {
    const layer = target.closest?.("[role=menu], [data-floating-target=panel], [aria-modal=true], dialog")
    return layer?.checkVisibility() && !layer.contains(this.element)
  }

  // A modal dialog or command palette that this menu isn't in is on top of it.
  get #isCovered() {
    const covers = document.querySelectorAll("dialog:modal, [data-command-target=panel]:not([hidden])")
    return [...covers].some((cover) => !cover.contains(this.element))
  }

  // --- roving navigation --------------------------------------------------

  get enabledItems() {
    return this.itemTargets.filter((el) => el.getAttribute("aria-disabled") !== "true")
  }

  focusItem(item) {
    this.itemTargets.forEach((el) => el.setAttribute("tabindex", el === item ? "0" : "-1"))
    item.focus()
  }

  focusFirst() {
    const items = this.enabledItems
    if (items.length) this.focusItem(items[0])
  }

  focusLast() {
    const items = this.enabledItems
    if (items.length) this.focusItem(items[items.length - 1])
  }

  // Menu keydown — delegated from items via bubbling.
  navigate(event) {
    const items = this.enabledItems
    if (!items.length && event.key !== "Escape") return
    const current = items.indexOf(document.activeElement)

    switch (event.key) {
      case "ArrowDown":
        event.preventDefault()
        this.focusItem(items[(current + 1) % items.length])
        break
      case "ArrowUp":
        event.preventDefault()
        // No item focused (current === -1): the panel itself holds focus —
        // its tabindex="-1" catches clicks on padding or a separator. APG says
        // ArrowUp enters at the LAST item; the modulo alone lands one short
        // of it. Same correction as combobox/command; typeAhead already
        // guards -1 with Math.max — this was the one unguarded path.
        this.focusItem(current === -1 ? items[items.length - 1] : items[(current - 1 + items.length) % items.length])
        break
      case "Home":
        event.preventDefault()
        this.focusItem(items[0])
        break
      case "End":
        event.preventDefault()
        this.focusItem(items[items.length - 1])
        break
      case "Escape":
        if (event.defaultPrevented) return // a tooltip on top took it
        event.preventDefault()
        this.#closeTopLayer()
        break
      case "Tab":
        // Let focus leave naturally to the next page element, but close the menu.
        this.close({ restoreFocus: false })
        break
      case "Enter":
      case " ":
        // The browser clicks a focused item itself (→ activate), except a link on Space.
        if (event.key === " ") this.#followLink(event)
        break
      default:
        if (event.key.length === 1 && !event.ctrlKey && !event.metaKey && !event.altKey) this.typeAhead(event.key)
    }
  }

  // A submenu's keys arrive here too, so this covers its links.
  #followLink(event) {
    const link = event.target.closest("a[href]")
    if (!link) return

    event.preventDefault()
    // A held key repeats, and the button that gets focus opens the menu on this link again.
    if (!event.repeat) link.click()
  }

  typeAhead(char) {
    this._typeAhead.push(char)

    // Pre-filtered: menu focuses by element, so disabled items can leave the set.
    const items = this.enabledItems
    const i = this._typeAhead.match(items, Math.max(0, items.indexOf(document.activeElement)))
    if (i !== -1) this.focusItem(items[i])
  }

  // --- activation ---------------------------------------------------------

  activate(event) {
    const item = event.currentTarget
    if (item.getAttribute("aria-disabled") === "true") {
      event.preventDefault()
      return
    }

    // Checkable items change state and leave the menu open (APG menu pattern), so a
    // multi-select view menu is usable in one pass. Plain items still close.
    switch (item.getAttribute("role")) {
      case "menuitemcheckbox":
        item.setAttribute("aria-checked", String(item.getAttribute("aria-checked") !== "true"))
        return
      case "menuitemradio": {
        const group = item.dataset.menuRadioGroup
        this.itemTargets
          .filter((el) => el.dataset.menuRadioGroup === group)
          .forEach((el) => el.setAttribute("aria-checked", String(el === item)))
        return
      }
    }

    this.close()
  }

  // --- context_menu: pointer / keyboard positioning -----------------------
  // (used by context_menu via EXTRA_STIMULUS; dropdown_menu never wires these)

  // Right-click: open the menu at the pointer. Re-opens at the new point if
  // already open (a second right-click moves the menu).
  openAt(event) {
    event.preventDefault()
    this.openValue ? this.focusFirst() : this.open()
    this.positionAt(event.clientX, event.clientY)
  }

  // Right-click is pointer-only (WCAG 2.1.1), and a key has no coordinates, so open at the host.
  // This runs before triggerKeydown, which then finds the menu already open.
  openContextKey(event) {
    const menuKey = (event.shiftKey && event.key === "F10") || event.key === "ContextMenu"
    if (!menuKey && !["Enter", " ", "ArrowDown", "ArrowUp"].includes(event.key)) return
    event.preventDefault()

    const focus = event.key === "ArrowUp" ? "last" : "first"
    if (!this.openValue) this.open({ focus })
    else focus === "last" ? this.focusLast() : this.focusFirst()

    const { left, bottom } = this.triggerTarget.getBoundingClientRect()
    this.positionAt(left, bottom)
  }

  // Kept inside the window, which needs an open menu: a hidden one has no size.
  positionAt(x, y) {
    const { width, height } = this.menuTarget.getBoundingClientRect()
    const { clientWidth, clientHeight } = document.documentElement
    this.menuTarget.style.left = `${Math.max(0, Math.min(x, clientWidth - width))}px`
    this.menuTarget.style.top = `${Math.max(0, Math.min(y, clientHeight - height))}px`
  }
}
