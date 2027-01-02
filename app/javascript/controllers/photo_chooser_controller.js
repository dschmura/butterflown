import { Controller } from "@hotwired/stimulus"

// "Choose from Your photos" on a memory's or a reflection's form: a dialog of the person's own photos, a page at a time.
// The form says which it has already, and is given those ticked once the dialog has closed. See /docs/developer/screens.
export default class extends Controller {
  static targets = ["frame", "lost", "list", "choice", "count", "add"]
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
    this.ask()
    setTimeout(() => this.modal.open())
  }

  ask() {
    this.found(true)
    this.frameTarget.removeAttribute("src")
    this.frameTarget.src = this.urlValue
  }

  askAgain() {
    this.turning = true
    this.ask()
  }

  // No connection, or a sign-in that ended: the form behind still has everything written.
  lost(event) {
    event.preventDefault()
    this.found(false)
  }

  found(found) {
    this.frameTarget.hidden = !found
    this.lostTarget.hidden = found
  }

  // The page redraws itself when someone joins, and would draw this empty again.
  stay(event) {
    if (this.modal.dialogTarget.open) event.preventDefault()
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
    this.count()
  }

  tick({ target }) {
    const { src, description = "", takenOn = "", place = "", framing = "", whole } = target.dataset
    if (target.checked) this.ticked.set(target.value, { id: target.value, src, alt_text: description, taken_on: takenOn, place, framing, whole })
    else this.ticked.delete(target.value)
    this.count()
  }

  add() {
    this.adding = true
    this.modal.close()
  }

  // The rest of the page can't be reached, or read out, until then.
  closed() {
    if (this.adding) this.dispatch("chosen", { detail: { photos: [...this.ticked.values()] } })
    this.adding = false
  }

  count() {
    const count = this.ticked.size
    const words = (key) => this.wordsValue[`${key}_${count === 1 ? "one" : "other"}`].replace("%{count}", count)
    this.countTarget.textContent = count === 0 ? this.offered : words("chosen")
    this.addTarget.textContent = count === 0 ? this.wordsValue.add_none : words("add")
    this.addTarget.disabled = count === 0
  }

  // Says that they have come, to someone who can't see it.
  get offered() {
    return this.hasListTarget ? this.listTarget.dataset.offered : ""
  }

  get modal() {
    return this.application.getControllerForElementAndIdentifier(this.element, "modal")
  }
}
