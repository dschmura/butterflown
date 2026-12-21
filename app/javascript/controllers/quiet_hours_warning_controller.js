import { Controller } from "@hotwired/stimulus"

// Warns when quiet hours are on with no day checked, and shows the urgent switch only while on.
// See /docs/developer/notifications
export default class extends Controller {
  static targets = ["warning", "urgent"]

  connect() {
    this.boundCheck = this.check.bind(this)
    this.element.addEventListener("change", this.boundCheck)
    this.check()
  }

  disconnect() {
    this.element.removeEventListener("change", this.boundCheck)
  }

  check() {
    const enabledInput = this.element.querySelector(
      'input[type="checkbox"][name="notification_preferences[quiet_hours][enabled]"]'
    )
    // Day chips render as type="checkbox" inside the sr-only span. The
    // hidden sentinel input shares the name but has type="hidden", so the
    // type filter excludes it cleanly.
    const dayInputs = this.element.querySelectorAll(
      'input[type="checkbox"][name="notification_preferences[quiet_hours][active_days][]"]'
    )

    const enabled = enabledInput?.checked === true
    const anyDayChecked = Array.from(dayInputs).some((cb) => cb.checked)

    if (this.hasWarningTarget) {
      this.warningTarget.classList.toggle("hidden", !(enabled && !anyDayChecked))
    }
    // The urgent switch only means something while quiet hours are on.
    if (this.hasUrgentTarget) {
      this.urgentTarget.classList.toggle("hidden", !enabled)
    }
  }
}
