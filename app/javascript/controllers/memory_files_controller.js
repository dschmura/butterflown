import { Controller } from "@hotwired/stimulus"
import { DirectUpload } from "@rails/activestorage"

const KINDS = { "application/pdf": "pdf" }

// Every file but a photo, beside the photos on a memory's form: uploaded at once, kept when the form is saved.
// It asks editor-messages about each file as an editor does, with an editor's events. See /docs/developer/screens.
export default class extends Controller {
  static targets = ["list", "template", "status"]
  static values = { url: String }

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
      this.tell("lexxy:upload-end", { file: { name: block.querySelector("[data-file-name]").textContent }, error: "left" })
    })
  }

  take({ detail: { files } }) {
    files.forEach((file) => this.offer(file))
  }

  offer(file) {
    if (this.tell("lexxy:file-accept", { file })) this.add(file)
  }

  add(file) {
    const block = this.place(file)
    const adding = block.querySelector("[data-file-adding]")
    adding.hidden = false
    this.uploading = (this.uploading ?? new Set()).add(block)
    this.statusTarget.textContent = `${file.name}: ${adding.textContent.trim()}`

    const progress = { directUploadWillStoreFileWithXHR: ({ upload }) => {
      upload.addEventListener("progress", ({ loaded, total }) => { adding.querySelector("progress").value = loaded / total })
    } }
    new DirectUpload(file, this.urlValue, progress).create((error, uploaded) => {
      this.uploading.delete(block)
      if (!block.isConnected) return

      if (error) this.takeOff(block)
      else this.keep(block, uploaded)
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
    const node = document.createElement("action-text-attachment")
    node.setAttribute("sgid", attachable_sgid)
    node.setAttribute("content-type", content_type)
    this.write(block, node)
    block.querySelector("[data-file-adding]").hidden = true
    this.statusTarget.textContent = ""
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

    this.takeOff(button.closest("[data-memory-file]"))
    const next = [...this.listTarget.querySelectorAll("[data-file-remove]")].at(-1) ?? this.form.querySelector("[data-memory-add-target='menu'] button")
    next.focus()
  }

  takeOff(block) {
    block.remove()
    this.statusTarget.textContent = ""
    this.dispatch("changed")
  }

  // Saved now, the file would be left out.
  waitForUploads(event) {
    const [block] = this.stillAdding
    if (!block) return

    event.preventDefault()
    event.stopImmediatePropagation()
    block.querySelector("[data-file-adding]").focus()
  }

  get stillAdding() {
    return [...this.listTarget.querySelectorAll("[data-memory-file]:has([data-file-adding]:not([hidden]))")]
  }

  // False when editor-messages said no.
  tell(name, detail) {
    return this.element.dispatchEvent(new CustomEvent(name, { cancelable: true, detail }))
  }
}
