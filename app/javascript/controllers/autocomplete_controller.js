import { Controller } from "@hotwired/stimulus"
import { nextActive } from "keyboard/keyboard_nav"
import * as topLayer from "overlays/top_layer"

const TEXT_KEYS = ["ArrowLeft", "ArrowRight", "Home", "End"]

export default class extends Controller {
  static targets = ["input", "list", "option", "status"]

  #picked = false
  #sent = null
  #saved = null
  #isUnsaved = false
  #beforeMorph = {}

  // Turbo's page cache keeps a list that was open.
  connect() {
    this.close()
    document.addEventListener("turbo:submit-start", this.#noteSending)
    document.addEventListener("turbo:submit-end", this.#noteSaved)
    this.element.addEventListener("turbo:before-morph-element", this.#prepareForMorph)
    this.element.addEventListener("turbo:before-morph-attribute", this.#keepTypedText)
    this.element.addEventListener("turbo:morph-element", this.#drawAfterMorph)
  }

  disconnect() {
    document.removeEventListener("turbo:submit-start", this.#noteSending)
    document.removeEventListener("turbo:submit-end", this.#noteSaved)
    this.element.removeEventListener("turbo:before-morph-element", this.#prepareForMorph)
    this.element.removeEventListener("turbo:before-morph-attribute", this.#keepTypedText)
    this.element.removeEventListener("turbo:morph-element", this.#drawAfterMorph)
  }

  suggest() {
    this.#picked = false
    if (this.inputTarget.value.trim() && this.#canSuggest) this.#open()
    else this.close()
  }

  // After a pick the browser sends a `change` of its own when the field is left.
  skipRepeat(event) {
    if (event.isTrusted && this.#picked) event.stopImmediatePropagation()
  }

  navigate(event) {
    // These keys belong to an input method. In Safari only the code 229 says so, for the last Enter.
    if (event.defaultPrevented || event.isComposing || event.keyCode === 229) return
    // An open list that scrolls would be a Tab stop of its own, before the next field.
    if (event.key === "Tab") return this.close()
    if (event.shiftKey || event.ctrlKey || event.altKey || event.metaKey) return

    if (["ArrowDown", "ArrowUp"].includes(event.key)) this.#move(event)
    else if (event.key === "Enter") this.#pickActive(event)
    else if (event.key === "Escape") this.#dismiss(event)
    else if (TEXT_KEYS.includes(event.key)) this.#highlight(null)
  }

  // A press on the list would take focus from the field, and that closes the list before the click.
  keepFocus(event) {
    event.preventDefault()
  }

  pick({ target }) {
    const option = this.optionTargets.find((option) => option.contains(target))
    if (option) this.#pick(option)
  }

  close() {
    topLayer.hide(this.listTarget)
    topLayer.disable(this.listTarget)
    this.listTarget.hidden = true
    this.inputTarget.setAttribute("aria-expanded", "false")
    this.#highlight(null)
    this.#announce("")
  }

  // The server sends the status empty. Filled again, the same count would be read out again.
  #prepareForMorph = (event) => {
    if (event.target === this.element) this.#beforeMorph = { isOpen: this.#isOpen, active: this.#active?.id }
    if (event.target === this.statusTarget) event.preventDefault()
    if (event.target === this.inputTarget) this.#compareWithTheServer()
  }

  // Decided once, because the value attribute is what the server last wrote until the morph changes it.
  #compareWithTheServer() {
    this.#isUnsaved = this.inputTarget.value !== (this.#saved ?? this.inputTarget.defaultValue)
    if (!this.#isUnsaved) this.#saved = null
  }

  #keepTypedText = (event) => {
    if (event.target === this.inputTarget && event.detail.attributeName === "value" && this.#isUnsaved) event.preventDefault()
  }

  #drawAfterMorph = ({ target }) => {
    if (target !== this.element) return
    if (!this.#beforeMorph.isOpen || !this.#canSuggest) return this.close()

    this.#open()
    this.#highlight(this.#shown.find((option) => option.id === this.#beforeMorph.active))
  }

  // What the form has sent is the server's to keep or change. What is typed meanwhile is not.
  #noteSending = ({ target }) => {
    if (target === this.inputTarget.form) this.#sent = this.inputTarget.value
  }

  #noteSaved = ({ target, detail: { success } }) => {
    if (success && target === this.inputTarget.form) this.#saved = this.#sent
  }

  #open() {
    const matches = this.#filter()
    if (matches.length === 0) {
      this.close()
      this.#announce(this.statusTarget.dataset.empty)
      return
    }

    this.listTarget.hidden = false
    topLayer.enable(this.listTarget)
    topLayer.show(this.listTarget)
    this.inputTarget.setAttribute("aria-expanded", "true")
    this.#highlight(null)
    this.#announce(this.#count(matches.length))
  }

  #filter() {
    const text = this.inputTarget.value.trim().toLowerCase()
    this.optionTargets.forEach((option) => { option.hidden = !option.textContent.toLowerCase().includes(text) })
    return this.#shown
  }

  #move(event) {
    if (!this.#canSuggest) return

    event.preventDefault()
    if (!this.#isOpen) this.#open()
    if (this.#isOpen) this.#highlight(nextActive(this.#shown, this.#shown.indexOf(this.#active), event.key))
  }

  // With nothing highlighted, Enter sends the form. A held key picks, and must not go on to send it.
  #pickActive(event) {
    if (event.repeat) return event.preventDefault()
    if (!this.#active) return this.close()

    event.preventDefault()
    this.#pick(this.#active)
  }

  // Only the first Escape is for the list. The next one is for the dialog around it.
  #dismiss(event) {
    if (!this.#isOpen) return

    event.preventDefault()
    this.close()
  }

  // Closed last, because the field suggests again when it hears its own `input`.
  #pick(option) {
    if (this.inputTarget.value !== option.textContent) {
      this.inputTarget.value = option.textContent
      this.inputTarget.dispatchEvent(new Event("input", { bubbles: true }))
      this.#picked = true
      this.inputTarget.dispatchEvent(new Event("change", { bubbles: true }))
    }
    this.close()
  }

  #highlight(option) {
    this.optionTargets.forEach((other) => other.setAttribute("aria-selected", String(other === option)))
    if (!option) return this.inputTarget.removeAttribute("aria-activedescendant")

    this.inputTarget.setAttribute("aria-activedescendant", option.id)
    option.scrollIntoView({ block: "nearest" })
  }

  #count(number) {
    const { one, other } = this.statusTarget.dataset
    return number === 1 ? one : other.replace("%{count}", number)
  }

  // Written only when it changes, or the same count is read out at every key.
  #announce(text) {
    if (this.statusTarget.textContent !== text) this.statusTarget.textContent = text
  }

  // A script can fill in the field while the person is somewhere else.
  get #canSuggest() {
    return document.activeElement === this.inputTarget && !this.inputTarget.readOnly
  }

  get #isOpen() {
    return !this.listTarget.hidden
  }

  get #shown() {
    return this.optionTargets.filter((option) => !option.hidden)
  }

  get #active() {
    return this.#shown.find((option) => option.id === this.inputTarget.getAttribute("aria-activedescendant"))
  }
}
