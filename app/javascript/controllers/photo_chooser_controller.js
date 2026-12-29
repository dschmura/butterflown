import { Controller } from "@hotwired/stimulus"

// "Choose from Your photos" on a memory's or a reflection's form: a dialog of the person's own photos, a page at a time.
// The form says which it has already, and is given those ticked once the dialog has closed. See /docs/developer/screens.
export default class extends Controller {
  static targets = ["frame", "list", "choice", "count", "add"]
  static values = { url: String, words: Object }

  initialize() {
    this.ticked = new Map()
    this.here = []
  }

  // Asked for each time, so a photo added or described meanwhile shows. The menu that opened this has to close first.
  open({ detail: { here } }) {
    this.here = here
    this.ticked.clear()
    this.adding = false
    this.turning = false
    this.choiceTargets.forEach((choice) => this.choiceTargetConnected(choice))
    this.count()
    this.frameTarget.removeAttribute("src")
    this.frameTarget.src = this.urlValue
    setTimeout(() => this.application.getControllerForElementAndIdentifier(this.element, "modal").open())
  }

  // One ticked on another page is still ticked when its page comes back.
  choiceTargetConnected(choice) {
    const here = this.here.includes(choice.value)
    choice.disabled = here
    choice.checked = here || this.ticked.has(choice.value)
    choice.closest("label").querySelector("[data-photo-here]").hidden = !here
  }

  // Turning the page takes away the link that was pressed.
  drawn() {
    if (this.turning) this.listTarget.focus()
    this.turning = true
  }

  tick({ target }) {
    const { src, description = "", takenOn = "", place = "" } = target.dataset
    target.checked ? this.ticked.set(target.value, { id: target.value, src, alt_text: description, taken_on: takenOn, place }) : this.ticked.delete(target.value)
    this.count()
  }

  add() {
    this.adding = true
    this.application.getControllerForElementAndIdentifier(this.element, "modal").close()
  }

  // The rest of the page can't be reached, or read out, until then.
  closed() {
    if (this.adding) this.dispatch("chosen", { detail: { photos: [...this.ticked.values()] } })
    this.adding = false
  }

  count() {
    const count = this.ticked.size
    const words = (key) => this.wordsValue[`${key}_${count === 1 ? "one" : "other"}`].replace("%{count}", count)
    this.countTarget.textContent = count === 0 ? "" : words("chosen")
    this.addTarget.textContent = count === 0 ? this.wordsValue.add_none : words("add")
    this.addTarget.disabled = count === 0
  }
}
