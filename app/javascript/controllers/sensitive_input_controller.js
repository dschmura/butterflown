import { Controller } from "@hotwired/stimulus"

const MOST_TRIES_A_SECOND = 20

export default class extends Controller {
  static targets = ["input", "toggle", "copy"]
  static values = { show: String, hide: String, showLabel: String, hideLabel: String }

  #sent = null
  #saved = null
  #isUnsaved = false
  #emptied = null
  #isBeingCopied = false
  #tries = 0
  #noCache = Object.assign(document.createElement("meta"), { name: "turbo-cache-control", content: "no-cache" })
  #headObserver = new MutationObserver(() => this.#updatePageCache())

  initialize() {
    // Without it Turbo can't tell this tag from an app's own, and keeps only one of the two.
    this.#noCache.setAttribute("data-sensitive-input-tag", "")
  }

  connect() {
    document.addEventListener("submit", this.#maskBeforeSending, true)
    document.addEventListener("turbo:submit-start", this.#noteSending)
    document.addEventListener("turbo:submit-end", this.#noteSaved)
    document.addEventListener("turbo:visit", this.#maskBeforeLeaving)
    document.addEventListener("turbo:before-cache", this.#waitForCopy)
    document.addEventListener("turbo:before-frame-render", this.#emptyWithItsFrame)
    document.addEventListener("turbo:before-frame-morph", this.#fillAgain)
    document.addEventListener("turbo:frame-render", this.#fillPermanent)
    window.addEventListener("pagehide", this.#forgetTyping)
    this.element.addEventListener("turbo:before-morph-element", this.#prepareForMorph)
    this.element.addEventListener("turbo:before-morph-attribute", this.#keepAsLeft)
    this.element.addEventListener("turbo:morph-element", this.#drawAfterMorph)
    this.#tries = 0
    this.#headObserver.observe(document.head, { childList: true })
    this.#buttons.forEach((button) => { button.hidden = false })
  }

  disconnect() {
    document.removeEventListener("submit", this.#maskBeforeSending, true)
    document.removeEventListener("turbo:submit-start", this.#noteSending)
    document.removeEventListener("turbo:submit-end", this.#noteSaved)
    document.removeEventListener("turbo:visit", this.#maskBeforeLeaving)
    document.removeEventListener("turbo:before-cache", this.#waitForCopy)
    document.removeEventListener("turbo:before-frame-render", this.#emptyWithItsFrame)
    document.removeEventListener("turbo:before-frame-morph", this.#fillAgain)
    document.removeEventListener("turbo:frame-render", this.#fillPermanent)
    window.removeEventListener("pagehide", this.#forgetTyping)
    this.element.removeEventListener("turbo:before-morph-element", this.#prepareForMorph)
    this.element.removeEventListener("turbo:before-morph-attribute", this.#keepAsLeft)
    this.element.removeEventListener("turbo:morph-element", this.#drawAfterMorph)
    this.#headObserver.disconnect()
    if (this.hasInputTarget) this.inputTarget.type = "password"
    this.#noCache.remove()
  }

  // A stream can put in a new field, and a secret with it.
  inputTargetConnected() {
    this.#draw()
  }

  toggle() {
    if (this.#isBeingCopied) return setTimeout(() => this.toggle())

    this.#setType(this.#isShown ? "password" : "text")
  }

  // Someone who is typing goes on typing.
  keepFocus(event) {
    if (document.activeElement === this.inputTarget) event.preventDefault()
  }

  // The browser may keep what was in a text field, and offer it next time.
  #maskBeforeSending = ({ target }) => {
    if (target === this.inputTarget.form) this.#mask()
  }

  #mask = () => this.#setType("password")

  // Before Turbo copies the page, so the rest of what was typed on it is there after Back.
  #maskBeforeLeaving = ({ detail: { url, action } }) => {
    const isRefresh = action === "replace" && new URL(url).pathname === location.pathname
    if (!isRefresh) this.#mask()
  }

  // Turbo has read the tag by now and copies the page one timer later, so Show waits for two.
  #waitForCopy = () => {
    this.#isBeingCopied = true
    setTimeout(() => setTimeout(() => { this.#isBeingCopied = false }))
  }

  // Turbo copies a frame before it changes it, with its fields as they are, a masked one too.
  #emptyWithItsFrame = ({ target }) => {
    if (!target.contains(this.element)) return

    const { defaultValue, value, type, selectionStart, selectionEnd } = this.inputTarget
    this.#emptied = { frame: target, defaultValue, value, type, selection: [selectionStart, selectionEnd] }
    this.inputTarget.removeAttribute("value")
    this.inputTarget.value = ""
    this.#mask()
  }

  // The copy is made by now, and a frame that is morphed keeps its fields.
  #fillAgain = ({ target }) => {
    if (target !== this.#emptied?.frame) return

    const { defaultValue, value, type, selection } = this.#emptied
    this.#emptied = null
    if (defaultValue) this.inputTarget.defaultValue = defaultValue
    this.inputTarget.value = value
    if (document.activeElement === this.inputTarget) this.inputTarget.setSelectionRange(...selection)
    this.#setType(type)
  }

  // Turbo carries a permanent field over to the new frame, and says nothing before it does.
  #fillPermanent = (event) => {
    if (this.element.closest("[data-turbo-permanent]")) this.#fillAgain(event)
  }

  // The browser can bring back the whole page, and Show would give away what was typed.
  #forgetTyping = () => {
    this.inputTarget.value = this.inputTarget.defaultValue
    this.#mask()
  }

  // Turbo empties the masked fields of a page it keeps, but not a shown one, nor the server's value in the HTML.
  // The tag is taken away and never changed, because a copy Turbo has just made still reads it.
  #updatePageCache() {
    if (!this.#isShown && !this.inputTarget.defaultValue) return this.#noCache.remove()

    if (this.#isKeptOut) return
    if (this.#tries >= MOST_TRIES_A_SECOND) return this.#becomePlain()

    this.#tries += 1
    setTimeout(() => { this.#tries -= 1 }, 1000)
    // The last tag counts. The app's own rule gets a tag before this one, so neither changes the other.
    if (!document.querySelector("meta[name=turbo-cache-control]")) window.Turbo?.cache?.resetCacheControl()
    document.head.append(this.#noCache)
  }

  // A script of the app's takes the tag away each time. Turbo empties a masked field in its copy,
  // but not the HTML, so without a tag the secret must not be in the HTML and can't be shown.
  #becomePlain() {
    const { value, defaultValue } = this.inputTarget
    this.#tries = Infinity
    this.#headObserver.disconnect()
    this.#noCache.remove()
    this.#saved ??= defaultValue
    this.inputTarget.type = "password"
    this.inputTarget.removeAttribute("value")
    this.inputTarget.value = value
    if (document.activeElement === this.toggleTarget) this.inputTarget.focus()
    this.toggleTarget.hidden = true
  }

  // Turbo takes the tag out whenever it writes the head for another page, and a rule can come after it.
  get #isKeptOut() {
    const rules = Array.from(document.head.querySelectorAll("meta[name=turbo-cache-control]"))
    const place = rules.indexOf(this.#noCache)
    return place >= 0 && rules.slice(place).every(({ content }) => content === "no-cache")
  }

  // Decided once, because the value attribute is what the server last wrote until the morph changes it.
  #prepareForMorph = ({ target }) => {
    if (target !== this.inputTarget) return

    this.#isUnsaved = target.value !== (this.#saved ?? target.defaultValue)
    if (!this.#isUnsaved) this.#saved = null
  }

  // A refresh brings what the server knows: a masked field, no buttons, and not what was typed.
  #keepAsLeft = (event) => {
    const { target, detail: { attributeName } } = event
    const isTyped = attributeName === "value" && this.#isUnsaved
    if (target === this.inputTarget && (isTyped || attributeName === "type")) event.preventDefault()
    if (this.#buttons.includes(target) && attributeName === "hidden") event.preventDefault()
  }

  #drawAfterMorph = ({ target }) => {
    if ([this.element, this.inputTarget].includes(target)) this.#draw()
  }

  // What the form has sent is the server's to keep, change or clear. What is typed meanwhile is not.
  #noteSending = ({ target }) => {
    if (target === this.inputTarget.form) this.#sent = this.inputTarget.value
  }

  #noteSaved = ({ target, detail: { success } }) => {
    if (success && target === this.inputTarget.form) this.#saved = this.#sent
  }

  get #buttons() {
    return [this.toggleTarget, ...this.copyTargets]
  }

  get #isShown() {
    return this.inputTarget.type === "text"
  }

  // Changing the type of a field in use sends its cursor to the start once the page is laid out,
  // so that is done first, by asking for a size.
  #setType(type) {
    const { selectionStart, selectionEnd, selectionDirection } = this.inputTarget
    this.inputTarget.type = type
    if (document.activeElement === this.inputTarget) {
      this.inputTarget.getBoundingClientRect()
      this.inputTarget.setSelectionRange(selectionStart, selectionEnd, selectionDirection)
    }
    this.#draw()
  }

  // The button says what it will do, so it needs no pressed state.
  #draw() {
    this.#updatePageCache()
    this.toggleTarget.textContent = this.#isShown ? this.hideValue : this.showValue
    this.toggleTarget.setAttribute("aria-label", this.#isShown ? this.hideLabelValue : this.showLabelValue)
  }
}
