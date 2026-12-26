import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["list", "item", "remove", "empty", "status"]

  // Kept in the page, so Turbo's page cache has it too. It empties when the form has saved.
  static values = { removed: Array }

  #sent = []
  #refused = []

  connect() {
    this.statusTarget.textContent = ""
    document.addEventListener("turbo:submit-start", this.#noteSending)
    document.addEventListener("turbo:submit-end", this.#handBackAfterSave)
    this.element.addEventListener("turbo:before-morph-element", this.#keepAnnouncement)
    this.element.addEventListener("turbo:before-morph-attribute", this.#keepAsLeft)
    this.element.addEventListener("turbo:morph-element", this.#removeAgain)
  }

  disconnect() {
    document.removeEventListener("turbo:submit-start", this.#noteSending)
    document.removeEventListener("turbo:submit-end", this.#handBackAfterSave)
    this.element.removeEventListener("turbo:before-morph-element", this.#keepAnnouncement)
    this.element.removeEventListener("turbo:before-morph-attribute", this.#keepAsLeft)
    this.element.removeEventListener("turbo:morph-element", this.#removeAgain)
  }

  // A tag can be there from the start or arrive with a refresh.
  removeTargetConnected(button) {
    button.hidden = false
  }

  remove({ currentTarget: button }) {
    const item = this.itemTargets.find((tag) => tag.contains(button))
    const place = this.itemTargets.indexOf(item)
    const { value, label, removedText } = item.dataset
    item.remove()
    this.removedValue = [...this.removedValue, value]
    this.#showWhatIsLeft()
    this.#focusNear(place)
    this.statusTarget.textContent = removedText

    this.element.dispatchEvent(new Event("change", { bubbles: true }))
    this.dispatch("removed", { detail: { value, label } })
  }

  // Focus is on the next button by now, and a held Enter would press that one too.
  ignoreHeldKey(event) {
    if (event.repeat) event.preventDefault()
  }

  // Written again, it would be announced again.
  #keepAnnouncement = (event) => {
    if (event.target === this.statusTarget) event.preventDefault()
  }

  #keepAsLeft = (event) => {
    const { target, detail: { attributeName } } = event
    const isButton = attributeName === "hidden" && this.removeTargets.includes(target)
    const isRemovedList = attributeName === "data-tag-group-removed-value" && target === this.element
    if (isButton || isRemovedList) event.preventDefault()
  }

  // The server still sends a tag until the form has saved. One it no longer sends is forgotten here,
  // unless a refused form was sent without it: that form comes back as it was, and nothing is saved.
  #removeAgain = ({ target }) => {
    if (target !== this.element) return

    const returned = this.itemTargets.filter((item) => this.removedValue.includes(item.dataset.value))
    const values = returned.map((item) => item.dataset.value)
    this.removedValue = this.removedValue.filter((value) => values.includes(value) || this.#refused.includes(value))
    returned.forEach((item) => item.remove())
    this.#showWhatIsLeft()
  }

  // What the form has sent is the server's to keep or change. A tag removed meanwhile is not.
  #noteSending = ({ target }) => {
    if (target.contains(this.element)) this.#sent = this.removedValue
  }

  #handBackAfterSave = ({ target, detail: { success } }) => {
    if (!target.contains(this.element)) return

    // A save that was cut short has no answer, and the server may have stored it.
    this.#refused = success === false ? this.#sent : []
    if (success) this.removedValue = this.removedValue.filter((value) => !this.#sent.includes(value))
  }

  // The next tag has moved into the empty place.
  #focusNear(place) {
    const next = this.removeTargets[place] ?? this.removeTargets[place - 1] ?? this.element
    next.focus()
  }

  #showWhatIsLeft() {
    this.listTarget.hidden = !this.hasItemTarget
    this.emptyTarget.hidden = this.hasItemTarget
  }
}
