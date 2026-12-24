import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static values = { timeout: { type: Number, default: 5000 }, stagger: { type: Number, default: 2000 } }
  static targets = ["progress"]

  connect() {
    this.prefersReducedMotion = window.matchMedia("(prefers-reduced-motion: reduce)").matches
    this.duration = this.remaining = this.timeoutValue + this.staggerDelay()
    this.animateIn()
    this.startAutoClose()
    this.startProgressBar()
  }

  disconnect() {
    clearTimeout(this.dismissTimer)
  }

  dismiss() {
    this.element.style.pointerEvents = "none"
    const duration = this.prefersReducedMotion ? 0 : 300

    this.element.style.transition = `opacity ${duration}ms ease-in`
    this.element.style.opacity = "0"

    setTimeout(() => this.element.remove(), duration)
  }

  pause() {
    if (!this.dismissTimer) return

    clearTimeout(this.dismissTimer)
    this.dismissTimer = null
    this.remaining -= performance.now() - this.startedAt
    this.showRemaining()
  }

  resume(event) {
    if (this.dismissTimer || this.isInUse(event)) return

    this.startAutoClose()
    this.startProgressBar()
  }

  // Asks the document, because focus stays in the toast when its window is left for another.
  isInUse({ type }) {
    if (this.element.contains(document.activeElement)) return true

    return type === "focusout" && this.element.matches(":hover")
  }

  animateIn() {
    if (this.prefersReducedMotion) {
      this.element.style.opacity = "1"
      return
    }

    this.element.style.opacity = "0"
    this.element.style.transform = "translateY(-8px)"
    requestAnimationFrame(() => {
      this.element.style.transition = "opacity 300ms ease-out, transform 300ms ease-out"
      this.element.style.opacity = "1"
      this.element.style.transform = "translateY(0)"
    })
  }

  startAutoClose() {
    this.startedAt = performance.now()
    this.dismissTimer = setTimeout(() => this.dismiss(), this.remaining)
  }

  startProgressBar() {
    if (!this.hasProgressTarget) return
    this.showRemaining()
    requestAnimationFrame(() => {
      if (!this.dismissTimer) return

      this.progressTarget.style.transition = `width ${this.remaining}ms linear`
      this.progressTarget.style.width = "0%"
    })
  }

  showRemaining() {
    if (!this.hasProgressTarget) return

    this.progressTarget.style.transition = "none"
    this.progressTarget.style.width = `${100 * Math.max(this.remaining, 0) / this.duration}%`
  }

  staggerDelay() {
    const container = this.element.parentElement
    if (!container) return 0
    const siblings = [...container.querySelectorAll('[data-controller="toast-pill"]')]
    const index = siblings.indexOf(this.element)
    return index * this.staggerValue
  }
}
