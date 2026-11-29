import { Controller } from "@hotwired/stimulus"

// The memory form's small helps: warning preview, audience-dependent fields, more photos on request.
// Without script every part stays visible and one photo can still be added. See /docs/developer/screens.
export default class extends Controller {
  static targets = ["warning", "preview", "audience", "people", "guests", "photos", "photoTemplate", "addPhoto", "announcer"]
  static values = { limit: Number, added: String }

  connect() {
    this.setUp()
  }

  // Also after a refused save: it renders at the same address, so Turbo morphs the page, keeps this
  // controller connected, and puts back what the server drew.
  setUp() {
    this.audienceChosen()
    if (this.hasAddPhotoTarget) this.addPhotoTarget.classList.remove("hidden")
    this.refreshAddPhoto()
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

  audienceChosen() {
    const chosen = this.audienceTargets.find((radio) => radio.checked)?.value
    this.showOnly(this.peopleTargets, chosen === "specific_people")
    this.showOnly(this.guestsTargets, chosen && chosen !== "only_me")
  }

  photoChosen(event) {
    const block = event.target.closest("[data-memory-new-photo]")
    const alt = block?.querySelector("input[name$='[alt_text]']")
    alt?.setAttribute("aria-required", event.target.files.length > 0 ? "true" : "false")
  }

  addPhoto() {
    if (this.newPhotos().length >= this.limitValue) return

    const number = this.photoNumber()
    const index = `${Date.now()}${Math.floor(Math.random() * 1000)}`
    const html = this.photoTemplateTarget.innerHTML.replaceAll("NEW_PHOTO", index).replaceAll("NEW_NUMBER", number)
    this.photosTarget.insertAdjacentHTML("beforeend", html)
    const block = this.newPhotos().at(-1)
    this.announcerTarget.textContent = this.addedValue.replace("%{number}", number)
    block.querySelector("input[type='file']")?.focus()
    this.refreshAddPhoto()
  }

  removePhoto(event) {
    event.target.closest("[data-memory-new-photo]")?.remove()
    this.refreshAddPhoto()
    this.addPhotoTarget.focus()
  }

  newPhotos() {
    return Array.from(this.photosTarget.querySelectorAll("[data-memory-new-photo]"))
  }

  photoNumber() {
    return this.element.querySelectorAll("[data-memory-photo], [data-memory-new-photo]").length + 1
  }

  refreshAddPhoto() {
    if (this.hasAddPhotoTarget) this.addPhotoTarget.disabled = this.newPhotos().length >= this.limitValue
  }

  showOnly(targets, shown) {
    targets.forEach((target) => {
      target.hidden = !shown
      target.querySelectorAll("input").forEach((input) => { input.disabled = !shown })
    })
  }
}
