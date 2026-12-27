import { Controller } from "@hotwired/stimulus"

// Tags on one item, changed where they stand: the box comes and goes in the item's frame. See /docs/developer/tags.
export default class extends Controller {
  static targets = ["box", "field", "form", "finish", "done", "message", "status"]

  // A suggestion picked is the tag they want; the field's own `change`, on leaving it, isn't.
  picked(event) {
    if (event.target === this.fieldTarget && !event.isTrusted) this.formTarget.requestSubmit()
  }

  // Nothing typed is no mistake: a second press of Enter finds the field already emptied.
  send(event) {
    if (!this.hasFormTarget || event.target !== this.formTarget || this.fieldTarget.value.trim()) return

    event.preventDefault()
    this.fieldTarget.focus()
  }

  // Emptied at once, so the next word can be typed while this one is on its way.
  sending({ target }) {
    if (!this.hasFormTarget || target !== this.formTarget) return

    this.word = this.fieldTarget.value
    this.fieldTarget.value = ""
  }

  // Not found: someone else took the tag off first, so ask again what the item carries.
  sent({ detail: { success, fetchResponse } }) {
    const status = fetchResponse?.statusCode
    if (!success && ![422, 429].includes(status) && this.hasFieldTarget) this.fieldTarget.value ||= this.word ?? ""
    this.word = null
    if (status === 404) this.frame.reload()
  }

  // Turbo redraws a moment after this and focuses later still; a key pressed between the two would be lost.
  keepTyped({ detail }) {
    const draw = detail.render
    detail.render = (...frames) => {
      const typed = this.hasFieldTarget ? this.fieldTarget.value : ""
      draw(...frames)
      if (!this.hasFieldTarget) return

      if (typed) this.fieldTarget.value = typed
      this.fieldTarget.focus()
    }
  }

  drawn() {
    if (this.hasBoxTarget) this.boxTarget.scrollIntoView({ block: "nearest" })
    if (this.hasFieldTarget && this.fieldTarget.ariaInvalid === "true" && this.fieldTarget.value === this.fieldTarget.defaultValue) this.fieldTarget.select()
    this.statusTarget.textContent = this.hasMessageTarget ? this.messageTarget.textContent : ""
    if (!this.hasBoxTarget && document.activeElement === document.body) this.opener?.focus()
  }

  done(event) {
    if (!this.hasFieldTarget || !this.fieldTarget.value.trim()) return

    event.preventDefault()
    this.finishTarget.disabled = false
    this.formTarget.requestSubmit()
  }

  // The first Escape is for the list of suggestions, and none is for the dialog around the box.
  close(event) {
    if (event.defaultPrevented || !this.hasBoxTarget) return

    event.preventDefault()
    this.frame.src = this.doneTarget.href
  }

  // The memory or the sign-in has gone: the page itself says which.
  lost(event) {
    event.preventDefault()
    window.location.reload()
  }

  get frame() {
    return this.element.querySelector("turbo-frame")
  }

  get opener() {
    return document.querySelector(`a[data-turbo-frame="${this.frame.id}"]`)
  }
}
