import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["toast", "blank"]
  #timers = new Map()
  #hovered = new WeakSet()
  #focusedBefore = null
  #changedByMorph = new WeakSet()
  #connected = false
  #waiting = []
  #frame = null

  connect() {
    this.element.addEventListener("turbo:before-morph-element", this.#compare)
    this.element.addEventListener("turbo:before-morph-attribute", this.#stayOpen)
    this.element.addEventListener("turbo:morph-element", this.#showNewMessage)
    this.#connected = true
    this.#showWhatThePageCameWith()
  }

  disconnect() {
    this.element.removeEventListener("turbo:before-morph-element", this.#compare)
    this.element.removeEventListener("turbo:before-morph-attribute", this.#stayOpen)
    this.element.removeEventListener("turbo:morph-element", this.#showNewMessage)
    this.#timers.forEach(({ id }) => clearTimeout(id))
    this.#timers.clear()
    this.#connected = false
    cancelAnimationFrame(this.#frame)
    this.#addWaiting()
    this.#hovered = new WeakSet()
    this.#stopIgnoring()
  }

  // A toast can be added below, or arrive with a refresh. Those there from the start wait for connect.
  toastTargetConnected(toast) {
    if (this.#connected) this.#show(toast)
  }

  // Triggered by: window.dispatchEvent(new CustomEvent("toaster:add", { detail: { message, title, severity, duration } }))
  add({ detail }) {
    this.#refuseOldNames(detail)
    const toast = this.#buildToast(detail)
    this.element.appendChild(toast)
  }

  dismiss({ currentTarget }) {
    const toast = currentTarget.closest("[data-toaster-target='toast']")
    const fromKeyboard = toast?.querySelector(":focus-visible")
    this.#hide(toast)
    if (!fromKeyboard) return

    document.addEventListener("keydown", this.#ignoreHeldKey, true)
    document.addEventListener("keyup", this.#stopIgnoring, true)
    this.#focusAfter(toast)
  }

  // Until it is let go, a held Enter would press whatever gets focus next.
  #ignoreHeldKey = (event) => {
    if (event.repeat) event.preventDefault()
  }

  #stopIgnoring = () => {
    document.removeEventListener("keydown", this.#ignoreHeldKey, true)
    document.removeEventListener("keyup", this.#stopIgnoring, true)
  }

  // The next toast still showing, else the nearest one above, else where focus was before the stack.
  #focusAfter(dismissed) {
    const toasts = this.toastTargets
    const place = toasts.indexOf(dismissed)
    const nearest = [...toasts.slice(place + 1), ...toasts.slice(0, place).reverse()]
      .find(toast => toast.dataset.open === "true")
    const button = nearest?.querySelector("[data-action~='click->toaster#dismiss']")
    ;(button ?? this.#focusedBefore)?.focus()
  }

  // A screen reader reads only what is added to a live region, so new toasts leave the stack for
  // a whole frame and are added again. One that is already open has been read.
  #showWhatThePageCameWith() {
    const toasts = this.toastTargets
    toasts.filter(toast => toast.dataset.open === "true").forEach(toast => this.#show(toast))
    this.#waiting = toasts.filter(toast => toast.dataset.open !== "true")
    this.#waiting.forEach(toast => toast.remove())
    this.#frame = requestAnimationFrame(() => {
      this.#frame = requestAnimationFrame(() => this.#addWaiting())
    })
  }

  #addWaiting() {
    this.element.append(...this.#waiting)
    this.#waiting = []
  }

  #show(toast) {
    toast.addEventListener("pointerenter", this.#pointerEntered)
    toast.addEventListener("pointerleave", this.#pointerLeft)
    toast.addEventListener("focusin", this.#focusArrived)
    toast.addEventListener("focusout", this.#focusLeft)
    requestAnimationFrame(() => {
      toast.dataset.open = "true"
      const duration = parseInt(toast.dataset.toasterDurationParam ?? "4000")
      if (duration > 0 && !this.#timers.has(toast)) {
        this.#timers.set(toast, { left: duration })
        this.#runOrPause(toast)
      }
    })
  }

  // A morph can put a new message in an old toast's place. It is a new toast, with its own time.
  #compare = ({ target, detail: { newElement } }) => {
    if (newElement && this.toastTargets.includes(target) && target.textContent !== newElement.textContent) {
      this.#changedByMorph.add(target)
    }
  }

  // The server always sends a toast closed.
  #stayOpen = (event) => {
    if (event.detail.attributeName === "data-open" && this.toastTargets.includes(event.target)) event.preventDefault()
  }

  #showNewMessage = ({ target: toast }) => {
    if (!this.#changedByMorph.delete(toast)) return

    clearTimeout(this.#timers.get(toast)?.id)
    this.#timers.delete(toast)
    this.#show(toast)
  }

  #pointerEntered = ({ currentTarget: toast }) => {
    this.#hovered.add(toast)
    this.#runOrPause(toast)
  }

  #pointerLeft = ({ currentTarget: toast }) => {
    this.#hovered.delete(toast)
    this.#runOrPause(toast)
  }

  // Nothing is given when focus comes back from another window, so the earlier one is kept.
  #focusArrived = ({ currentTarget: toast, relatedTarget: from }) => {
    this.#runOrPause(toast)
    if (from && !this.element.contains(from)) this.#focusedBefore = from
  }

  #focusLeft = ({ currentTarget: toast, relatedTarget: to }) => {
    this.#runOrPause(toast)
    if (!this.element.contains(to) && !this.element.contains(document.activeElement)) this.#focusedBefore = null
  }

  // Asks the document, because focus is still in the toast when its window is left for another.
  #runOrPause(toast) {
    const timer = this.#timers.get(toast)
    if (!timer) return

    const inUse = this.#hovered.has(toast) || toast.contains(document.activeElement)
    if (inUse && timer.id) {
      clearTimeout(timer.id)
      this.#timers.set(toast, { left: timer.left - (performance.now() - timer.since) })
    } else if (!inUse && !timer.id) {
      const id = setTimeout(() => this.#hide(toast), timer.left)
      this.#timers.set(toast, { ...timer, id, since: performance.now() })
    }
  }

  #hide(toast) {
    if (!toast) return
    clearTimeout(this.#timers.get(toast)?.id)
    this.#timers.delete(toast)
    toast.dataset.open = "false"
    toast.addEventListener("transitionend", () => {
      if (toast.dataset.open === "false") toast.remove()
    }, { once: true })
  }

  // As the Ruby component does: a failure must not show as any other toast.
  #refuseOldNames({ variant, severity }) {
    const [option, old] = variant == null ? ["severity", severity] : ["variant", variant]
    if (option === "severity" && old !== "destructive") return

    const severities = ["default", "info", "success", "warning", "danger"]
    const use = old === "destructive" ? "danger" : old
    if (![...severities, "error", "alert"].includes(use)) {
      throw new Error(`toaster: use severity: instead of variant: "${old}". Severities: ${severities.join(", ")}`)
    }

    throw new Error(`toaster: use severity: "${use}" instead of ${option}: "${old}"`)
  }

  // The flash keys mean what they do in the Ruby component.
  #buildToast({ message = "", title = "", severity = "default", duration = 4000 }) {
    const name = { error: "danger", alert: "warning" }[severity] ?? severity
    const blank = this.blankTargets.find(({ dataset }) => dataset.severity === name) ?? this.blankTargets[0]
    const toast = blank.content.firstElementChild.cloneNode(true)
    toast.dataset.toasterDurationParam = duration
    toast.querySelector("[data-slot=description]").textContent = message
    const heading = toast.querySelector("[data-slot=title]")
    if (title) heading.textContent = title
    else heading.remove()
    return toast
  }
}
