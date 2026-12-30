import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["dialog", "panel"]
  static values = {
    open: { type: Boolean, default: false },
    enterTransform: { type: String, default: "scale(1)" },
    leaveTransform: { type: String, default: "scale(0.95)" }
  }

  initialize() {
    this.handleCancel = this.handleCancel.bind(this)
    this.handleClick = this.handleClick.bind(this)
    this.keepOpen = this.keepOpen.bind(this)
    this.closeAfterSave = this.closeAfterSave.bind(this)
    this.closeTimer = null
  }

  connect() {
    // Neutralize the panel's class-supplied scale on every path — TW4
    // compiles scale-95 to the separate scale: property, which composes with
    // the inline transform below instead of overriding it; paths that skip
    // animateIn (server-rendered open dialogs) otherwise rest 5% shrunken.
    if (this.hasPanelTarget) this.panelTarget.style.scale = "1"

    this.prefersReducedMotion = window.matchMedia("(prefers-reduced-motion: reduce)").matches
    this.element.addEventListener("turbo:before-morph-attribute", this.keepOpen)
    this.element.addEventListener("turbo:submit-end", this.closeAfterSave)

    // Once: a refresh can reconnect a dialog the visitor has already closed.
    if (this.openValue && !this.openedOnConnect) {
      this.openedOnConnect = true
      this.open()
      // Nobody pressed its button, but closing should leave them at it, not at the top of the page.
      this.previouslyFocused = this.element.querySelector("[data-action*='modal#open']") || this.previouslyFocused
    }
  }

  disconnect() {
    this.element.removeEventListener("turbo:before-morph-attribute", this.keepOpen)
    this.element.removeEventListener("turbo:submit-end", this.closeAfterSave)
  }

  dialogTargetConnected(dialog) {
    dialog.addEventListener("cancel", this.handleCancel)
    dialog.addEventListener("click", this.handleClick)

    // Moving an open dialog drops it from the top layer but leaves `open` on it.
    if (this.previouslyFocused && dialog.open && !dialog.matches(":modal")) {
      dialog.close()
      dialog.showModal()
    }
  }

  dialogTargetDisconnected(dialog) {
    dialog.removeEventListener("cancel", this.handleCancel)
    dialog.removeEventListener("click", this.handleClick)
    if (dialog.isConnected) return // moved, not removed

    clearTimeout(this.closeTimer)
    this.closeTimer = null

    // A dialog torn out of the DOM while open closes with no native focus restore.
    if (dialog.open) {
      dialog.close()
      this.restoreFocus()
    }
  }

  // Stacking is supported and needs no help: a second showModal() puts that dialog above
  // this one in the top layer, moves the focus trap, and gives it Escape. This used to
  // warn that stacked modals were unsupported and then stack them anyway.
  open() {
    if (this.dialogTarget.open) return

    this.previouslyFocused = document.activeElement
    this.dialogTarget.showModal()
    this.animateIn()
  }

  close() {
    if (this.closeTimer) return

    this.animateOut(() => {
      if (this.dialogTarget.open) {
        this.dialogTarget.close()
      }
      this.restoreFocus()
    })
  }

  // Focus the opener again — unless it left the DOM while the dialog was open
  // (a detached node's focus() is a silent no-op and focus falls to <body>, a
  // 2.4.3 loss). Fall back to the page's stable focus anchor: the skip-link
  // <main tabindex="-1"> every host layout carries.
  restoreFocus() {
    const target = this.previouslyFocused?.isConnected
      ? this.previouslyFocused
      : document.querySelector('main[tabindex="-1"]')
    target?.focus()
    this.previouslyFocused = null
  }

  handleEscOnPage() {
    // When ESC is pressed on a page with a modal controller but the dialog
    // is NOT open, navigate back. When the dialog IS open, the native
    // <dialog> cancel event handles it (see handleCancel).
    if (!this.dialogTarget.open) {
      window.history.back()
    }
  }

  // Private

  // The server doesn't know the dialog is open, so a morph would take away `open` and the
  // panel's inline styles. The browser would still hold the page inert behind nothing.
  keepOpen(event) {
    if (!this.hasDialogTarget || !this.dialogTarget.open) return

    const { target, detail: { attributeName } } = event
    if ((target === this.dialogTarget && attributeName === "open") ||
        (this.hasPanelTarget && target === this.panelTarget && attributeName === "style")) {
      event.preventDefault()
    }
  }

  // A save that redirects the page is finished with its dialog.
  // One answered inside a frame, or by a stream, leaves the page where it was.
  closeAfterSave({ target, detail: { fetchResponse, formSubmission } }) {
    if (!fetchResponse?.redirected || formSubmission.fetchRequest.headers["Turbo-Frame"]) return
    if (fetchResponse.contentType?.startsWith("text/vnd.turbo-stream.html")) return

    if (this.dialogTarget.open && this.dialogTarget.contains(target)) this.close()
  }

  handleCancel(event) {
    event.preventDefault()
    try {
      this.close()
    } catch {
      this.dialogTarget.close()
    }
  }

  handleClick(event) {
    if (event.target === this.dialogTarget) {
      this.close()
    }
  }

  animateIn() {
    const panel = this.panelTarget
    panel.style.scale = "1"
    if (this.prefersReducedMotion) {
      panel.style.opacity = "1"
      panel.style.transform = this.enterTransformValue
      document.dispatchEvent(new CustomEvent("modal:opened"))
      return
    }

    panel.style.opacity = "0"
    panel.style.transform = this.leaveTransformValue
    requestAnimationFrame(() => {
      const duration = getComputedStyle(document.documentElement)
        .getPropertyValue("--modal-animation-duration").trim() || "200ms"
      panel.style.transition = `opacity ${duration} ease-out, transform ${duration} ease-out`
      panel.style.opacity = "1"
      panel.style.transform = this.enterTransformValue

      const ms = parseInt(duration, 10) || 200
      setTimeout(() => {
        document.dispatchEvent(new CustomEvent("modal:opened"))
      }, ms)
    })
  }

  animateOut(callback) {
    if (this.prefersReducedMotion) {
      this.panelTarget.style.opacity = "0"
      callback()
      return
    }

    const duration = getComputedStyle(document.documentElement)
      .getPropertyValue("--modal-animation-duration").trim() || "200ms"
    this.panelTarget.style.transition = `opacity ${duration} ease-in, transform ${duration} ease-in`
    this.panelTarget.style.opacity = "0"
    this.panelTarget.style.transform = this.leaveTransformValue

    const ms = parseInt(duration, 10) || 200
    this.closeTimer = setTimeout(() => {
      this.closeTimer = null
      callback()
    }, ms)
  }
}
