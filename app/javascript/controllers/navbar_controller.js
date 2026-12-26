import { Controller } from "@hotwired/stimulus"

// The mobile menu behind the hamburger. The menu is md:hidden, so none of this shows on a wide screen.
export default class extends Controller {
  static targets = ["menu", "toggle"]

  #mousePressed = false

  connect() {
    document.addEventListener("mousedown", this.#noteMousePress, true)
    this.element.addEventListener("focusout", this.#closeOnFocusOut)
  }

  disconnect() {
    document.removeEventListener("mousedown", this.#noteMousePress, true)
    this.element.removeEventListener("focusout", this.#closeOnFocusOut)
  }

  // A refresh can replace an open panel with a closed one.
  menuTargetConnected(menu) {
    if (this.hasToggleTarget) this.toggleTarget.setAttribute("aria-expanded", String(!menu.hidden))
  }

  toggle() {
    this.menuTarget.hidden ? this.open() : this.close()
  }

  open() {
    this.menuTarget.hidden = false
    this.toggleTarget.setAttribute("aria-expanded", "true")
  }

  close({ restoreFocus = false } = {}) {
    if (!this.hasMenuTarget || this.menuTarget.hidden) return
    this.menuTarget.hidden = true
    this.toggleTarget.setAttribute("aria-expanded", "false")
    if (restoreFocus) this.toggleTarget.focus()
  }

  closeOnEscape(event) {
    if (event.key !== "Escape" || event.defaultPrevented) return
    if (!this.hasMenuTarget || !this.menuTarget.checkVisibility() || this.#isCovered) return

    event.preventDefault()
    this.close({ restoreFocus: true })
  }

  // A modal dialog that this menu isn't in is on top of it.
  get #isCovered() {
    return [...document.querySelectorAll("dialog:modal")].some((dialog) => !dialog.contains(this.element))
  }

  // The browser moves focus before the timeout runs. Closing then would move the page from under the mouse.
  #noteMousePress = () => {
    this.#mousePressed = true
    setTimeout(() => { this.#mousePressed = false })
  }

  // A mouse press is left to closeOnClickOutside.
  #closeOnFocusOut = ({ relatedTarget }) => {
    if (this.#mousePressed || !relatedTarget || this.element.contains(relatedTarget)) return

    // A modal dialog gives focus back to the menu when it closes.
    if (!relatedTarget.closest("dialog:modal")) this.close()
  }

  closeOnClickOutside(event) {
    if (!this.element.contains(event.target)) this.close()
  }
}
