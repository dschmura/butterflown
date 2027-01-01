import { Controller } from "@hotwired/stimulus"

const TEXT_FIELD = "textarea, input:not([type=file], [type=checkbox], [type=radio], [type=button], [type=submit], [type=range], [type=color])"

// The browser gives every screenshot the same name.
const NAMELESS = /^image\.(\w+)$/

// Shows WHICH files a file input has selected — the native control only shows a count
// ("3 files"). On change: one pill per file into the list (cloned from the <template>),
// and the selection mirrored into the always-present sr-only status live region.
// INVARIANT: file names are written via textContent, never innerHTML — names are
// user-controlled. The one/many/none values are host-supplied strings with
// %{count}/%{names} placeholders.
export default class extends Controller {
  static targets = ["input", "list", "pill", "status", "refusal"]
  static values = { one: String, many: String, none: String, remove: String, removed: String }

  connect() {
    this.element.addEventListener("turbo:before-morph-element", this.#keepNames)
    this.element.addEventListener("turbo:morph-element", this.#dropLostNames)
  }

  disconnect() {
    this.element.removeEventListener("turbo:before-morph-element", this.#keepNames)
    this.element.removeEventListener("turbo:morph-element", this.#dropLostNames)
  }

  update() {
    this.#showFiles()
    this.statusTarget.textContent = this.#announcement(this.#files)
    if (this.hasRefusalTarget) this.refusalTarget.textContent = ""
  }

  // Text that comes with a picture of itself, as from a spreadsheet, belongs in the text field.
  paste(event) {
    const { files, types } = event.clipboardData
    if (event.defaultPrevented || files.length === 0 || !this.#isForThisField) return
    if (this.#isWriting && types.includes("text/plain")) return

    event.preventDefault()
    const accepted = Array.from(files).filter((file) => this.#accepts(file))
    if (accepted.length === 0) {
      this.refusalTarget.textContent = this.refusalTarget.dataset.text
    } else if (this.inputTarget.multiple) {
      this.#replaceFiles(accepted.reduce((all, file) => [...all, this.#named(file, all)], this.#files))
    } else {
      this.#replaceFiles([this.#named(accepted[0], [])])
    }
  }

  remove({ currentTarget: button }) {
    const place = this.#removeButtons.indexOf(button)
    const { name } = this.#files[place]
    this.#replaceFiles(this.#files.toSpliced(place, 1))
    const next = this.#removeButtons[place] ?? this.#removeButtons[place - 1] ?? this.inputTarget
    next.focus()
    this.statusTarget.textContent = `${this.removedValue.replaceAll("%{name}", () => name)} ${this.#announcement(this.#files)}`
  }

  // Focus is on the next button by now, and a held Enter would press that one too.
  ignoreHeldKey(event) {
    if (event.repeat) event.preventDefault()
  }

  get #files() {
    return Array.from(this.inputTarget.files)
  }

  get #isWriting() {
    const { activeElement } = document
    return activeElement.isContentEditable || activeElement.matches(TEXT_FIELD)
  }

  // The field that has focus, or else the first in the form being filled in. Outside a form, the only one there is.
  get #isForThisField() {
    const { activeElement } = document
    const form = activeElement.form ?? activeElement.closest("form")
    const fields = this.#pasteFields
    if (!form && !this.#isWriting) return fields.length === 1 && fields[0] === this.inputTarget

    const inForm = fields.filter((field) => form && field.form === form)
    return (inForm.find((field) => field === activeElement) ?? inForm[0]) === this.inputTarget
  }

  // Those a person can use now: not behind an open dialog, or in a closed one.
  get #pasteFields() {
    const dialogs = [...document.querySelectorAll("dialog:modal")]
    return [...document.querySelectorAll("[data-file-input-paste-value=true] input[type=file]")].filter((field) =>
      !field.disabled && field.checkVisibility() && dialogs.every((dialog) => dialog.contains(field)))
  }

  #accepts({ name, type }) {
    const kinds = this.inputTarget.accept.toLowerCase().split(",").map((kind) => kind.trim()).filter(Boolean)
    return kinds.length === 0 || kinds.some((kind) =>
      kind.startsWith(".") ? name.toLowerCase().endsWith(kind) : kind.endsWith("/*") ? type.startsWith(kind.slice(0, -1)) : type === kind)
  }

  #named(file, others) {
    const [, extension] = file.name.match(NAMELESS) ?? []
    if (!extension) return file

    const now = new Date()
    const [year, month, day, ...time] = [now.getFullYear(), now.getMonth() + 1, now.getDate(), now.getHours(), now.getMinutes(), now.getSeconds()]
      .map((part) => String(part).padStart(2, "0"))
    const base = `pasted-${year}-${month}-${day}-${time.join("")}`
    let name = `${base}.${extension}`
    for (let next = 2; others.some((other) => other.name === name); next++) name = `${base}-${next}.${extension}`
    return new File([file], name, { type: file.type, lastModified: file.lastModified })
  }

  get #removeButtons() {
    return Array.from(this.listTarget.querySelectorAll("button"))
  }

  // The page hears of it as it does when a person chooses files.
  #replaceFiles(files) {
    const transfer = new DataTransfer()
    files.forEach((file) => transfer.items.add(file))
    this.inputTarget.files = transfer.files
    for (const type of ["input", "change"]) this.inputTarget.dispatchEvent(new Event(type, { bubbles: true }))
  }

  #showFiles() {
    this.listTarget.replaceChildren(...this.#files.map((file) => this.#item(file)))
    this.listTarget.hidden = this.#files.length === 0
  }

  // Left alone rather than written again, which would announce the names again.
  #keepNames = (event) => {
    if (event.target === this.element) this.#countBeforeMorph = this.inputTarget.files.length
    const showsNames = event.target === this.listTarget || event.target === this.statusTarget
    if (showsNames && this.inputTarget.files.length > 0) event.preventDefault()
  }

  // An input whose id changed is a new input, without the files.
  #dropLostNames = ({ target }) => {
    if (target === this.element && this.inputTarget.files.length !== this.#countBeforeMorph) this.update()
  }

  #countBeforeMorph = 0

  #item(file) {
    const item = this.pillTarget.content.firstElementChild.cloneNode(true)
    const name = item.querySelector("[data-name]") ?? item
    name.textContent = file.name
    item.querySelector("button")?.setAttribute("aria-label", this.removeValue.replaceAll("%{name}", () => file.name))
    const picture = item.querySelector("img")
    if (picture && file.type.startsWith("image/")) this.#show(file, picture)
    return item
  }

  // Hidden until it has loaded, because a browser can't read every kind of picture.
  #show(file, picture) {
    const url = URL.createObjectURL(file)
    picture.onload = () => {
      picture.hidden = false
      URL.revokeObjectURL(url)
    }
    picture.onerror = () => URL.revokeObjectURL(url)
    picture.src = url
  }

  #announcement(files) {
    if (files.length === 0) return this.noneValue
    const template = files.length === 1 ? this.oneValue : this.manyValue
    return template
      .replaceAll("%{count}", String(files.length))
      .replaceAll("%{names}", files.map((file) => file.name).join(", "))
  }
}
