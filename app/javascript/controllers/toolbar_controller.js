import { Controller } from "@hotwired/stimulus"

const CONTROLS = "button, a[href], input:not([type=hidden]), select, textarea, summary"
// A menu or a panel inside the toolbar has its own keys.
const PANELS = "[role=menu], [role=listbox], [role=dialog], dialog, [popover]"

// One Tab stop for the whole toolbar; the arrow keys, Home and End move between its controls.
export default class extends Controller {
  #stop = null
  #sized = new WeakSet()

  connect() {
    this.#stop = this.#controls.find((control) => control.getAttribute("tabindex") === "0")
    this.#changes.observe(this.element, { attributes: true, childList: true, subtree: true })
    this.#watchFieldsets()
    this.#keepOneStop()
  }

  disconnect() {
    this.#changes.disconnect()
    this.#sizes.disconnect()
    this.#sized = new WeakSet()
  }

  // Tab comes back to the control that last had focus.
  remember({ target }) {
    if (!this.#usable.includes(target)) return

    this.#stop = target
    this.#keepOneStop()
  }

  move(event) {
    if (event.defaultPrevented || event.shiftKey || event.ctrlKey || event.altKey || event.metaKey) return
    if (event.isComposing || this.#cursorCanMove(event)) return

    const to = this.#destination(event.key, event.target)
    if (!to) return

    event.preventDefault()
    to.focus()
  }

  // A menu button opens its menu with Down and Up too, which would leave no way past it in a
  // column. Enter and Space still open it.
  passMenuButton(event) {
    if (this.element.getAttribute("aria-orientation") !== "vertical" || !this.#arrowsIn(this.element).includes(event.key)) return
    if (!event.target.matches("[aria-haspopup]:not(input, [aria-expanded=true])")) return

    this.move(event)
    if (event.defaultPrevented) event.stopPropagation()
  }

  // A box that hides its cursor, such as a number, reports null. Staying would strand people in it.
  #cursorCanMove({ target, key }) {
    const { selectionStart: start, selectionEnd: end, value, readOnly } = target
    if ((start ?? null) === null || readOnly) return false
    if (start !== end || key === "Home" || key === "End") return true

    const [back, forward] = this.#arrowsIn(target)
    return (key === back && start > 0) || (key === forward && end < value.length)
  }

  // Counts from the place among all controls, because the one with focus may have been disabled.
  #destination(key, from) {
    const controls = this.#controls
    const usable = this.#usable
    const place = controls.indexOf(from)
    if (place < 0) return null

    const [back, forward] = this.#arrowsIn(this.element)
    switch (key) {
      case forward: return usable.find((control) => controls.indexOf(control) > place) ?? usable[0]
      case back: return usable.findLast((control) => controls.indexOf(control) < place) ?? usable.at(-1)
      case "Home": return usable[0]
      case "End": return usable.at(-1)
      default: return null
    }
  }

  // A box can read the other way from its toolbar.
  #arrowsIn(element) {
    if (this.element.getAttribute("aria-orientation") === "vertical") return ["ArrowUp", "ArrowDown"]

    const rightToLeft = getComputedStyle(element).direction === "rtl"
    return rightToLeft ? ["ArrowRight", "ArrowLeft"] : ["ArrowLeft", "ArrowRight"]
  }

  #keepOneStop = () => {
    const usable = this.#usable
    if (!usable.includes(this.#stop)) this.#stop = usable[0]

    this.#controls.forEach((control) => {
      const tabindex = this.#sharesTheStop(control) ? "0" : "-1"
      if (control.getAttribute("tabindex") !== tabindex) control.setAttribute("tabindex", tabindex)
      if (this.#sized.has(control)) return

      this.#sized.add(control)
      this.#sizes.observe(control)
    })
  }

  // A fieldset around the toolbar can turn every control on or off without a change in here.
  #watchFieldsets() {
    for (let node = this.element.closest("fieldset"); node; node = node.parentElement?.closest("fieldset")) {
      this.#changes.observe(node, { attributeFilter: ["disabled"] })
    }
  }

  #changes = new MutationObserver(this.#keepOneStop)
  // A control hidden from outside, as a breakpoint does, shows up only as a change of size.
  #sizes = new ResizeObserver(this.#keepOneStop)

  // The browser already makes one stop of a radio group, and picks the checked one.
  #sharesTheStop(control) {
    if (control === this.#stop) return true

    return control.type === "radio" && this.#stop?.type === "radio" && control.name !== "" && control.name === this.#stop.name
  }

  get #controls() {
    return [...this.element.querySelectorAll(CONTROLS)].filter((control) => {
      const panel = control.closest(PANELS)
      return !panel || panel.contains(this.element)
    })
  }

  get #usable() {
    return this.#controls.filter((control) => !control.matches(":disabled, [aria-disabled=true]") && this.#shows(control))
  }

  // Looks no further than the toolbar, which may itself be in a panel that is still closed.
  #shows(control) {
    if (getComputedStyle(control).visibility !== getComputedStyle(this.element).visibility) return false

    for (let node = control; node !== this.element; node = node.parentElement) {
      const folded = node.localName !== "summary" && node.parentElement.matches("details:not([open])")
      if (folded || node.inert || getComputedStyle(node).display === "none") return false
    }
    return true
  }
}
