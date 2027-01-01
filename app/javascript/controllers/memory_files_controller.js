import { Controller } from "@hotwired/stimulus"
import { DirectUpload } from "@rails/activestorage"

const KINDS = { "application/pdf": "pdf" }

// Every file but a photo, beside the photos on a memory's form: uploaded at once, kept when the form is saved.
// It asks editor-messages about each file as an editor does, with an editor's events. See /docs/developer/screens.
export default class extends Controller {
  static targets = ["list", "template", "status"]
  static values = { url: String, words: Object }

  connect() {
    // A video's length takes a moment to read; one short enough is handed back this way.
    this.element.contents = { uploadFiles: (files) => files.forEach((file) => this.offer(file)) }
    this.form = this.element.closest("form")
    this.waitForUploads = this.waitForUploads.bind(this)
    this.form.addEventListener("submit", this.waitForUploads, { capture: true })
    this.letGoOfTheLeftBehind()
  }

  disconnect() {
    this.form.removeEventListener("submit", this.waitForUploads, { capture: true })
  }

  // A page gone back to shows an upload that stopped when it was left.
  letGoOfTheLeftBehind() {
    this.stillAdding.filter((block) => !this.uploading?.has(block)).forEach((block) => {
      this.takeOff(block)
      this.tell("lexxy:upload-end", { file: { name: this.nameOf(block) }, error: "left" })
    })
  }

  take({ detail: { files } }) {
    files.forEach((file) => this.offer(file))
  }

  offer(file) {
    const asked = { file }
    if (this.tell("lexxy:file-accept", asked)) this.add(file)
    else if (asked.reading) this.hold(file, asked.reading)
  }

  // A video has its place while its length is read, which it loses if it is refused.
  async hold(file, reading) {
    const block = this.start(file)
    this.held = (this.held ?? new Map()).set(file, block)
    await reading
    if (this.held.delete(file) && block.isConnected) this.letGo(block)
  }

  add(file) {
    const block = this.held?.get(file) ?? this.start(file)
    this.held?.delete(file)
    if (block.isConnected) this.send(file, block)
  }

  start(file) {
    const block = this.place(file)
    const adding = block.querySelector("[data-file-adding]")
    adding.hidden = false
    this.uploading = (this.uploading ?? new Set()).add(block)
    this.say(`${file.name}: ${adding.textContent.trim()}`)
    return block
  }

  send(file, block) {
    const adding = block.querySelector("[data-file-adding]")
    const progress = { directUploadWillStoreFileWithXHR: ({ upload }) => {
      upload.addEventListener("progress", ({ loaded, total }) => { adding.querySelector("progress").value = loaded / total })
    } }
    new DirectUpload(file, this.urlValue, progress).create((error, uploaded) => {
      if (!block.isConnected) return

      if (error) this.letGo(block)
      else this.keep(block, uploaded)
      if ("removed" in block.dataset) return

      this.tell("lexxy:upload-end", { file, error: error ? String(error) : null })
    })
  }

  place(file) {
    this.placed = (this.placed ?? 0) + 1
    const index = `${Date.now()}${String(this.placed).padStart(4, "0")}`
    this.listTarget.insertAdjacentHTML("beforeend", this.templateTarget.innerHTML.replaceAll("NEW_FILE", index))
    const block = this.listTarget.lastElementChild
    block.querySelector("[data-file-name]").textContent = file.name
    this.draw(block, file)
    this.dispatch("changed")
    return block
  }

  draw(block, file) {
    const kind = KINDS[file.type] ?? file.type.split("/")[0]
    const icon = block.querySelector(`[data-file-icon='${kind}']`)
    if (icon) icon.hidden = false
    if (kind !== "video") return

    const still = document.createElement("video")
    Object.assign(still, { muted: true, playsInline: true, preload: "metadata", className: "size-full object-cover" })
    still.setAttribute("aria-hidden", "true")
    still.onloadeddata = () => { icon.hidden = true; still.hidden = false }
    still.hidden = true
    still.src = `${URL.createObjectURL(file)}#t=0.5`
    block.querySelector("[data-file-picture]").append(still)
  }

  // What the words of a memory hold for a file.
  keep(block, { attachable_sgid, content_type }) {
    this.uploading.delete(block)
    const node = document.createElement("action-text-attachment")
    node.setAttribute("sgid", attachable_sgid)
    node.setAttribute("content-type", content_type)
    this.write(block, node)
    this.stopWaiting(block)
    if (!("removed" in block.dataset)) this.say(this.wordsValue.added.replace("%{name}", () => this.nameOf(block)))
  }

  letGo(block) {
    this.uploading.delete(block)
    this.stopWaiting(block)
    this.takeOff(block)
  }

  // Whoever pressed Save too soon was brought here: on to the next one still being added, or back to what they pressed.
  stopWaiting(block) {
    const adding = block.querySelector("[data-file-adding]")
    const waited = adding.contains(document.activeElement)
    adding.hidden = true
    if (waited) (this.stillAdding[0]?.querySelector("[data-file-adding]") ?? this.pressed ?? block.querySelector("[data-file-caption]")).focus()
  }

  write(block, node) {
    const caption = block.querySelector("[data-file-caption]").value.trim()
    if (caption) node.setAttribute("caption", caption)
    else node.removeAttribute("caption")
    block.querySelector("[data-file-words]").value = node.outerHTML
  }

  captioned({ target }) {
    if (!target.matches("[data-file-caption]")) return

    const block = target.closest("[data-memory-file]")
    const held = document.createElement("template")
    held.innerHTML = block.querySelector("[data-file-words]").value
    const node = held.content.querySelector("action-text-attachment")
    if (node) this.write(block, node)
  }

  // Enter in any box among the photos and files would send the whole memory.
  stay(event) {
    if (!event.isComposing && event.target.matches("input[type=text]")) event.preventDefault()
  }

  remove({ target }) {
    const button = target.closest("[data-file-remove]")
    if (!button) return

    const block = button.closest("[data-memory-file]")
    this.takeOff(block, { moveFocus: true })
    this.say(this.wordsValue.removed.replace("%{name}", () => this.nameOf(block)))
  }

  // One refused may go while its caption is being written.
  takeOff(block, { moveFocus = block.contains(document.activeElement) } = {}) {
    const next = (block.nextElementSibling ?? block.previousElementSibling)?.querySelector("[data-file-caption]")
    block.remove()
    this.dispatch("changed")
    if (moveFocus) (next ?? this.form.querySelector("[data-memory-add-target='menu'] button")).focus()
  }

  // Saved now, the file would be left out.
  waitForUploads(event) {
    const [block] = this.stillAdding
    if (!block) return

    event.preventDefault()
    event.stopImmediatePropagation()
    this.pressed = event.submitter
    block.querySelector("[data-file-adding]").focus()
  }

  get stillAdding() {
    return [...this.listTarget.querySelectorAll("[data-memory-file]:not([data-removed]):has([data-file-adding]:not([hidden]))")]
  }

  nameOf(block) {
    return block.querySelector("[data-file-name]").textContent
  }

  // Together when they come together, or only the last would be heard.
  say(sentence) {
    if (!this.saying) setTimeout(() => {
      this.statusTarget.textContent = this.saying.join(" ")
      this.saying = null
    })
    this.saying = [...this.saying ?? [], sentence]
  }

  // False when editor-messages said no.
  tell(name, detail) {
    return this.element.dispatchEvent(new CustomEvent(name, { cancelable: true, detail }))
  }
}
