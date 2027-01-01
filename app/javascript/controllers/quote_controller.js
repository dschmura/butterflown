import { Controller } from "@hotwired/stimulus"

const GAP = 8

// How long after a press its click can still come.
const CLICK_DELAY = 400

const TRIX_BLOCKS = ["bullet", "number", "quote", "code", "heading1"]

// Puts a passage, or the selected part of it, in a field as a quote.
// INVARIANT: only text is taken from the passage, never its HTML, because other people wrote it.
export default class extends Controller {
  static targets = ["passage", "shortcut"]
  static values = { to: String, intro: String }

  #held = ""
  #latest = ""
  #releasing = null

  // Turbo's page cache keeps the button as it was.
  connect() {
    this.hide()
  }

  disconnect() {
    clearTimeout(this.#releasing)
  }

  // A press can clear the selection before its click arrives.
  hold() {
    clearTimeout(this.#releasing)
    this.#held = this.#selected
  }

  release() {
    if (this.#held) this.#releasing = setTimeout(() => this.#letGo(), CLICK_DELAY)
  }

  // Keeps the button beside the selection as it changes, but not during a press on the button.
  follow() {
    if (this.#held) return

    // Safari clears the selection as the keyboard reaches the button.
    const selected = this.#selected
    if (selected || document.activeElement?.parentElement !== this.element) this.#latest = selected
    const range = selected && this.#selectedRange
    if (range) this.#showBeside(range.getBoundingClientRect())
    else this.hide()
  }

  forget() {
    this.#latest = ""
  }

  hide() {
    this.shortcutTarget.hidden = true
  }

  // A click from the keyboard has no count.
  add({ detail }) {
    const selected = (detail > 0 ? this.#held : this.#latest) || this.#selected
    this.#letGo()
    this.forget()
    this.hide()
    const lines = this.#lines(selected || this.passageTarget.innerText)
    const field = this.#field
    if (field.matches("trix-editor")) this.#addToTrix(field, lines)
    else if (field.matches("lexxy-editor")) this.#addToLexxy(field, lines)
    else this.#addToText(field, lines)
  }

  #letGo() {
    clearTimeout(this.#releasing)
    this.#held = ""
    this.follow()
  }

  // Above the text, or below where there is no room, or where a phone shows its own menu above.
  #showBeside(text) {
    const button = this.shortcutTarget
    button.hidden = false
    const box = this.element.getBoundingClientRect()
    const above = text.top - button.offsetHeight - GAP
    const isBelow = above < 0 || matchMedia("(pointer: coarse)").matches
    const middle = text.left + text.width / 2 - button.offsetWidth / 2 - box.left
    button.style.top = `${(isBelow ? text.bottom + GAP : above) - box.top}px`
    button.style.left = `${Math.max(0, Math.min(middle, box.width - button.offsetWidth))}px`
  }

  get #field() {
    const field = document.getElementById(this.toValue)
    if (!field) throw new Error(`quote: there is no field with the id "${this.toValue}"`)

    return field
  }

  #addToText(field, lines) {
    const typed = field.value.trimEnd()
    const quoted = lines.map((line) => `> ${line}`.trimEnd()).join("\n")
    const added = [typed && "", this.introValue, quoted].filter((part, index) => index === 0 ? typed : part).join("\n\n")
    field.setRangeText(`${added}\n\n`, typed.length, field.value.length, "end")
    field.dispatchEvent(new Event("input", { bubbles: true }))
    field.focus()
    field.scrollTop = field.scrollHeight
  }

  #addToTrix(field, lines) {
    const { editor } = field
    editor.recordUndoEntry("Quote")
    editor.setSelectedRange(editor.getDocument().toString().length - 1)
    this.#startPlainLine(editor)
    editor.insertHTML(this.#quoteBlock(lines, "div"))
    field.focus()
  }

  // As a person does, who presses Enter until the list or quote they were in has ended.
  #startPlainLine(editor) {
    const isPlain = () => !TRIX_BLOCKS.some((name) => editor.attributeIsActive(name))
    const isEmpty = () => /(^|\n)\n$/.test(editor.getDocument().toString())
    for (let presses = 0; presses < 20 && !(isPlain() && isEmpty()); presses++) editor.insertLineBreak()
  }

  // Setting the value cancels an upload. Lexxy is invalid until they end, and says so itself.
  #addToLexxy(field, lines) {
    if (field.validity.customError) return field.reportValidity()

    field.value += this.#quoteBlock(lines, "p")
    field.focus()
    const selection = getSelection()
    selection.selectAllChildren(field.querySelector("[contenteditable]"))
    selection.collapseToEnd()
  }

  // Built from text nodes, so what looks like HTML in the passage stays text. The empty line is for the cursor.
  #quoteBlock(lines, block) {
    const html = document.createElement("div")
    if (this.introValue) html.append(this.#element(block, this.introValue))
    html.append(this.#element("blockquote", ...lines.flatMap((line, index) => index === 0 ? line : [document.createElement("br"), line])))
    html.append(this.#element(block, document.createElement("br")))
    return html.innerHTML
  }

  #element(name, ...content) {
    const element = document.createElement(name)
    element.append(...content)
    return element
  }

  // Paragraphs stay apart by one empty line.
  #lines(text) {
    return text.trim().replace(/\n\s*\n/g, "\n\n").split("\n").map((line) => line.trimEnd())
  }

  get #selected() {
    const selection = getSelection()
    return this.#selectedRange ? selection.toString().trim() : ""
  }

  // Three clicks on the last paragraph select up to the start of what comes after the passage.
  get #selectedRange() {
    const selection = getSelection()
    if (selection.rangeCount === 0 || selection.isCollapsed) return null

    const range = selection.getRangeAt(0)
    const inside = range.cloneRange()
    if (!this.passageTarget.contains(range.startContainer)) return null
    if (!this.passageTarget.contains(range.endContainer)) inside.setEnd(this.passageTarget, this.passageTarget.childNodes.length)
    return range.toString().trim() === inside.toString().trim() ? inside : null
  }
}
