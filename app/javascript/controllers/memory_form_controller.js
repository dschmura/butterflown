import { Controller } from "@hotwired/stimulus"
import { dateField, fillDate } from "controllers/photo_date"

const stem = (name) => name.replace(/\.[^.]+$/, "")

// The memory form's small helps: warning preview, several photos picked at once, and their descriptions asked for
// while the browser still has the files. Without script one photo is added each save. See /docs/developer/screens.
export default class extends Controller {
  static targets = ["warning", "preview", "photos", "photoTemplate", "photoSection", "dropPlace", "addPhotos", "picker", "picked", "description"]
  static values = { limit: Number, maxBytes: Number, words: Object }

  connect() {
    this.setUp()
  }

  // Also after a refused save: it renders at the same address, so Turbo morphs the page, keeps this
  // controller connected, and puts back what the server drew.
  setUp() {
    this.addPhotosTargets.forEach((button) => { button.hidden = false })
    this.newPhotos().forEach((block) => {
      if (this.holdsAnothers(block)) this.fileInput(block).value = ""
      if (this.fileOf(block)) this.showPhoto(block)
      else if (this.untouched(block)) block.remove()
      else this.removeButton(block).hidden = false
    })
    this.refresh()
  }

  disconnect() {
    clearTimeout(this.timer)
  }

  previewSoon() {
    clearTimeout(this.timer)
    this.timer = setTimeout(() => this.preview(), 800)
  }

  preview() {
    clearTimeout(this.timer)
    const label = this.warningTarget.value.trim()
    const { template, empty } = this.previewTarget.dataset
    this.previewTarget.textContent = label ? template.replace("%{label}", label) : empty
  }

  // ---------- photos ----------

  choosePhotos() {
    this.pickerTarget.click()
  }

  photosPicked(event) {
    const files = [...event.target.files]
    event.target.value = ""
    this.takeAll(files)
  }

  // A file let go anywhere on the page is taken: a browser would otherwise open it and leave the form.
  dragPhotos(event) {
    if (!this.dropsHere(event)) return

    event.preventDefault()
    this.dropPlaceTarget.toggleAttribute("data-dragging", true)
  }

  dragLeft(event) {
    if (!event.relatedTarget) this.dropPlaceTarget.removeAttribute("data-dragging")
  }

  dropPhotos(event) {
    this.dropPlaceTarget.removeAttribute("data-dragging")
    if (!this.dropsHere(event)) return

    event.preventDefault()
    this.takeAll([...event.dataTransfer.files])
    // As a file field says it: a page that refreshes itself keeps only a form it knows was changed.
    this.photoSectionTarget.dispatchEvent(new Event("change", { bubbles: true }))
  }

  // The writing box and a file field each take what is dropped on them.
  dropsHere(event) {
    return !event.defaultPrevented && event.dataTransfer?.types.includes("Files") &&
      !event.target.closest?.("lexxy-editor, input[type=file]")
  }

  // What isn't a photo goes beside the photos as a file, or is refused with the reason.
  takeAll(files) {
    const photos = files.filter((file) => this.isPhoto(file))
    const others = files.filter((file) => !photos.includes(file))
    this.say([])
    if (others.length > 0) this.dispatch("files", { detail: { files: others } })
    if (photos.length > 0) this.takePhotos(photos)
    this.keepRoomToCount()
  }

  takePhotos(photos) {
    const tooBig = photos.filter((file) => file.size >= this.maxBytesValue)
    const leftOut = photos.filter((file) => !tooBig.includes(file)).filter((file) => !this.take(file))
    const added = photos.length - tooBig.length - leftOut.length
    this.say([
      added > 0 && !("replacing" in this.photoSectionTarget.dataset) && this.counted("added", added),
      ...tooBig.map((file) => this.named("too_big", file)),
      leftOut.length > 0 && this.counted("left_out", leftOut.length)
    ])
    this.refresh()
  }

  // Each is counted once it is in, beside the photos it was picked with. Its own name has been read out already.
  fileAdded({ detail: { error } }) {
    if (error) return

    this.filesAdded += 1
    this.countFiles()
  }

  // Blank until one is in, so its buttons don't move under a finger as it is counted.
  keepRoomToCount() {
    if (this.element.querySelector("[data-file-adding]:not([hidden])")) this.countFiles()
  }

  countFiles() {
    const line = this.pickedTarget.querySelector("[data-files-added]") ?? this.pickedTarget.appendChild(document.createElement("p"))
    line.dataset.filesAdded = ""
    line.ariaHidden = "true"
    line.textContent = this.filesAdded > 0 ? this.counted("files_added", this.filesAdded) : "\u00A0"
  }

  // One said to be added may be the one taken off.
  takenOff() {
    this.filesAdded = 0
    this.pickedTarget.querySelector("[data-files-added]")?.remove()
    this.keepRoomToCount()
    this.refresh()
  }

  // As a photo's own file field takes them.
  isPhoto(file) {
    const accepted = this.photoTemplateTarget.content.querySelector("input[type=file]").accept.split(",")
    return accepted.includes(file.type) || accepted.some((kind) => kind.startsWith(".") && file.name.toLowerCase().endsWith(kind))
  }

  photoChosen(event) {
    const block = event.target.closest("[data-memory-new-photo]")
    const file = this.fileOf(block)
    // How it was framed goes only with the photo a refused save lost.
    if (file && !this.lostAs(block, file)) block.querySelector("[data-photo-framing]").value = ""
    if (file) this.showPhoto(block)
    this.refresh()
  }

  removePhoto(event) {
    event.target.closest("[data-memory-new-photo]").remove()
    this.say([])
    this.refresh()
    const next = this.addPhotosTarget.checkVisibility() ? this.addPhotosTarget : this.dropPlaceTarget.querySelector("button")
    next.focus()
  }

  // A photo a refused save lost goes back where its description is; any other gets a place of its own.
  take(file) {
    const block = this.newPhotos().find((place) => this.waitsFor(place, file)) ?? this.addPlace()
    if (!block) return false

    const chosen = new DataTransfer()
    chosen.items.add(file)
    this.fileInput(block).files = chosen.files
    this.showPhoto(block)
    return true
  }

  waitsFor(block, file) {
    return !this.fileOf(block) && this.lostAs(block, file)
  }

  // Cleaning renames a photo to .jpg, so only the name before the extension is compared.
  lostAs(block, file) {
    return Boolean(block.dataset.photoLost) && stem(block.dataset.photoLost) === stem(file.name)
  }

  // Turbo keeps a file field's file while the photo the server draws around it changes.
  holdsAnothers(block) {
    const file = this.fileOf(block)
    return file && (this.isOwn(block) || (block.dataset.photoLost && !this.lostAs(block, file)))
  }

  get full() {
    return this.newPhotos().filter((block) => !this.isOwn(block)).length >= this.limitValue
  }

  addPlace() {
    if (this.full) return null

    this.dropAnUndo()
    return this.addBlock()
  }

  addBlock() {
    this.placesAdded = (this.placesAdded ?? 0) + 1
    const index = `${Date.now()}${String(this.placesAdded).padStart(4, "0")}`
    const number = this.element.querySelectorAll("[data-memory-photo], [data-memory-new-photo]").length + 1
    const html = this.photoTemplateTarget.innerHTML.replaceAll("NEW_PHOTO", index).replaceAll("NEW_NUMBER", number)
    this.photosTarget.insertAdjacentHTML("beforeend", html)
    return this.newPhotos().at(-1)
  }

  // Bringing a removed photo back must never pass the limit, so the oldest gives way to the one being added.
  dropAnUndo() {
    const added = this.photoSectionTarget.querySelectorAll("[data-memory-new-photo]:not([data-photo-id])")
    if (added.length >= this.limitValue) this.photoSectionTarget.querySelector("[data-memory-new-photo][data-removed]:not([data-photo-id])")?.remove()
  }

  showPhoto(block) {
    const file = this.fileOf(block)
    const preview = block.querySelector("[data-photo-preview]")
    const image = preview.querySelector("img")
    const url = URL.createObjectURL(file)
    // Some browsers can't draw an iPhone's HEIC; its name still says which photo it is.
    preview.hidden = false
    const undrawn = block.querySelector("[data-photo-undrawn]")
    undrawn.hidden = true
    image.onload = () => URL.revokeObjectURL(url)
    image.onerror = () => { URL.revokeObjectURL(url); preview.hidden = true; undrawn.hidden = false; this.refresh() }
    image.src = url
    block.querySelectorAll("[data-photo-name]").forEach((place) => { place.textContent = file.name })
    block.querySelector("[data-photo-file]").hidden = true
    this.removeButton(block).hidden = false
  }

  untouched(block) {
    const written = [...block.querySelectorAll("input[type=text]")].some((field) => field.value.trim() !== "")
    return !written && !this.isOwn(block) && !("photoLost" in block.dataset) && !block.querySelector("[aria-invalid=true]")
  }

  // Anywhere in the section: one moved among the saved photos leaves the place it was added in.
  newPhotos() {
    return Array.from(this.photoSectionTarget.querySelectorAll("[data-memory-new-photo]:not([data-removed])"))
  }

  fileInput(block) {
    return block.querySelector("input[type=file]")
  }

  fileOf(block) {
    return this.fileInput(block).files[0]
  }

  removeButton(block) {
    return block.querySelector("[data-photo-remove]")
  }

  // ---------- from Your photos ----------

  // The dialog is told which it needn't offer: those the memory will have once saved.
  chooseOwn() {
    const here = this.ownBlocks().filter((block) => !this.leaving(block)).map((block) => block.dataset.photoId)
    this.dispatch("choosing", { detail: { here } })
  }

  // Not uploaded or cleaned again, so any number can come at once.
  takeOwn({ detail: { photos } }) {
    const removed = (photo) => this.ownBlocks().find((block) => block.dataset.photoId === photo.id)
    const added = photos.filter((photo) => !removed(photo))
    photos.filter(removed).forEach((photo) => this.dispatch("returned", { detail: { photo: removed(photo) } }))
    added.forEach((photo) => this.placeOwn(photo))
    this.photoSectionTarget.dispatchEvent(new Event("change", { bubbles: true }))
    this.say([added.length > 0 && this.counted("added", added.length)])
    this.refresh()
  }

  // As the server draws one after a refused save.
  placeOwn(photo) {
    const block = this.addBlock()
    block.dataset.photoId = photo.id
    block.querySelector("[data-photo-own]").value = photo.id
    const note = block.querySelector("[data-photo-shared]")
    const [description, place] = ["alt_text", "place"].map((name) => block.querySelector(`input[name$='[${name}]']`))
    description.value = photo.alt_text
    place.value = photo.place
    fillDate(block, photo.taken_on)
    ;[description, dateField(block), place].forEach((field) => {
      field.setAttribute("aria-describedby", [field.getAttribute("aria-describedby"), note.id].filter(Boolean).join(" "))
    })
    const framing = block.querySelector("[data-photo-framing]")
    framing.value = framing.dataset.drawn = photo.framing
    framing.dataset.whole = photo.whole
    block.querySelector("[data-photo-preview] img").src = photo.src
    block.querySelector("[data-photo-preview]").hidden = false
    block.querySelector("[data-photo-undrawn]").hidden = true
    block.querySelector("[data-photo-file]").hidden = true
    note.hidden = false
    this.fileInput(block).disabled = true
  }

  ownBlocks() {
    return [...this.photoSectionTarget.querySelectorAll("[data-photo-id]")]
  }

  isOwn(block) {
    return "photoId" in block.dataset
  }

  leaving(block) {
    return block.disabled || Boolean(block.querySelector("input[type=checkbox][name$='[_destroy]']")?.checked)
  }

  // ---------- descriptions ----------

  audienceChanged(event) {
    if (event.target.name?.endsWith("[visibility]")) this.refresh()
  }

  // The server asks too, but its refusal would cost every photo chosen.
  checkDescriptions(event) {
    if (event.submitter?.name === "draft" || !this.sharing) return

    const missing = this.descriptionTargets.filter((description) => this.lacking(description))
    if (missing.length === 0) return

    event.preventDefault()
    missing.forEach((description) => this.mark(description, true))
    this.dispatch("missing", { detail: { photo: missing[0].closest("fieldset") } })
    this.descriptionField(missing[0]).focus()
  }

  descriptionWritten(event) {
    const description = event.target.closest("[data-memory-form-target='description']")
    if (event.target.value.trim() !== "") this.mark(description, false)
  }

  mark(description, missing) {
    const line = description.querySelector("[data-photo-missing]")
    if (line.hidden !== missing) return

    const field = this.descriptionField(description)
    const described = (field.getAttribute("aria-describedby") ?? "").split(" ").filter((id) => id && id !== line.id)
    line.hidden = !missing
    field.setAttribute("aria-invalid", String(missing))
    field.setAttribute("aria-describedby", (missing ? [line.id, ...described] : described).join(" "))
  }

  lacking(description) {
    return this.needsDescribing(description) && this.descriptionField(description).value.trim() === ""
  }

  needsDescribing(description) {
    const block = description.closest("[data-memory-new-photo]")
    if (block) return !block.disabled && (this.isOwn(block) || Boolean(this.fileOf(block)))

    return !description.closest("[data-memory-photo]").querySelector("input[type=checkbox][name$='[_destroy]']").checked
  }

  descriptionField(description) {
    return description.querySelector("input[type=text]")
  }

  // A reflection has no audience of its own: whoever sees the memory sees it.
  get sharing() {
    const audiences = [...this.element.querySelectorAll("input[type=radio][name$='[visibility]']")]
    return audiences.length === 0 || audiences.some((audience) => audience.checked && audience.value !== "only_me")
  }

  // ---------- words ----------

  counted(key, count) {
    return this.wordsValue[`${key}_${count === 1 ? "one" : "other"}`].replace("%{count}", count)
  }

  named(key, file) {
    return this.wordsValue[key].replace("%{name}", () => file.name)
  }

  say(lines) {
    this.filesAdded = 0
    this.pickedTarget.replaceChildren(...lines.filter(Boolean).map((line) => {
      const paragraph = document.createElement("p")
      paragraph.textContent = line
      return paragraph
    }))
  }

  refresh() {
    this.photoSectionTarget.hidden = !this.element.querySelector("[data-memory-photo], [data-memory-new-photo], [data-memory-file]")
    this.descriptionTargets.forEach((description) => {
      this.descriptionField(description).setAttribute("aria-required", String(this.sharing && this.needsDescribing(description)))
      if (!this.sharing) this.mark(description, false)
    })
    this.dispatch("changed")
  }
}
