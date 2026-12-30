import { Controller } from "@hotwired/stimulus"

const NAMED_ON_THE_LINE = 3
const NAMED_ON_THE_BUTTON = 2

// Says who will see the memory, beside its save button and on it, and shows only what that audience
// needs. Without script the choices stand alone and the buttons keep plain words. See /docs/developer/screens.
export default class extends Controller {
  static targets = ["panel", "answer", "seen", "line", "status", "choice", "people", "guests", "sharing", "private", "save", "draft", "who", "unnamed"]
  static values = { words: Object, named: Array, guests: Array, saved: String }

  connect() {
    this.setUp()
  }

  // Also after a refused save, when Turbo morphs back what the server drew.
  setUp() {
    this.#showWhatApplies()
    this.#say(this.#sentence)
  }

  changed() {
    this.setUp()
    this.statusTarget.textContent = this.#sentence
  }

  open(event) {
    event.preventDefault()
    this.panelTarget.open = true
    this.choiceTargets.find((choice) => choice.checked).focus()
  }

  #say(sentence) {
    this.lineTarget.textContent = sentence
    this.answerTarget.textContent = this.#answer
    this.seenTarget.hidden = false
    this.element.dataset.shared = String(this.#shared)
    this.saveTarget.value = this.#saveLabel
  }

  #showWhatApplies() {
    this.#enable(this.peopleTargets, this.#audience === "specific_people")
    this.#enable(this.guestsTargets, this.#audience === "community")
    this.sharingTargets.forEach((target) => { target.hidden = !this.#shared && !("filledIn" in target.dataset) })
    this.privateTargets.forEach((target) => { target.hidden = this.#shared })
    this.draftTargets.forEach((target) => { target.hidden = !this.#shared })
    this.#enable(this.whoTargets, !this.#anonymous)
    this.unnamedTargets.forEach((target) => { target.hidden = !this.#anonymous })
  }

  #enable(targets, shown) {
    targets.forEach((target) => {
      target.hidden = !shown
      target.querySelectorAll("input").forEach((input) => { input.disabled = !shown })
    })
  }

  get #sentence() {
    if (this.#audience === "specific_people" && this.#picked.length === 0) return this.wordsValue.nobody_yet

    const line = this.#audienceWords
    const others = this.#namedBesides.map((person) => person.name)
    return others.length > 0 ? this.#fill("and_named", { line, names: this.#list(others) }) : line
  }

  // The same people, for the row the choices are in.
  get #answer() {
    const others = this.#namedBesides.map((person) => person.name)
    if (this.#audience !== "specific_people") return [this.wordsValue[`answer_${this.#withGuests ? "community_and_guests" : this.#audience}`], ...others].join(", ")
    if (this.#picked.length === 0) return this.wordsValue.answer_nobody_yet

    return [this.wordsValue.you, ...this.#picked.map((person) => person.name), ...others].join(", ")
  }

  get #audienceWords() {
    if (this.#audience !== "specific_people") return this.wordsValue[this.#withGuests ? "community_and_guests" : this.#audience]
    if (this.#picked.length > NAMED_ON_THE_LINE) return this.#fill("people_counted", { number: this.#picked.length })

    return this.#fill("people", { names: this.#list([this.wordsValue.you, ...this.#picked.map((person) => person.name)]) })
  }

  get #saveLabel() {
    if (this.savedValue === this.#audience) return this.wordsValue.save_changes
    if (this.#audience !== "specific_people") return this.wordsValue[`save_${this.#audience}`]
    if (this.#picked.length === 0) return this.wordsValue.save_nobody_yet

    const names = [...this.#picked, ...this.#namedBesides].map((person) => person.name)
    return names.length > NAMED_ON_THE_BUTTON
      ? this.#fill("save_people_counted", { number: names.length })
      : this.#fill("save_people", { names: this.#list(names) })
  }

  // Members the author named on the memory see it once shared, whoever its audience holds.
  get #namedBesides() {
    if (!this.#shared) return []
    if (this.#audience === "community") return this.#named.filter((person) => person.guest && !this.#withGuests)

    const picked = this.#picked.map((person) => person.id)
    return this.#named.filter((person) => !picked.includes(person.id))
  }

  // As ticked on the form; from the server for an author who can't name anyone now.
  get #named() {
    if (!this.hasWhoTarget) return this.namedValue

    return this.#ticked(this.whoTargets)
      .map((person) => ({ ...person, guest: this.guestsValue.includes(person.id) }))
  }

  get #anonymous() {
    return this.element.querySelector("input[type=checkbox][name='memory[anonymous]']")?.checked ?? false
  }

  get #audience() {
    return this.choiceTargets.find((choice) => choice.checked)?.value ?? "only_me"
  }

  get #shared() {
    return this.#audience !== "only_me"
  }

  get #withGuests() {
    return this.#audience === "community" && this.guestsTargets.some((target) => target.querySelector("input[type=checkbox]")?.checked)
  }

  get #picked() {
    return this.#ticked(this.peopleTargets)
  }

  #ticked(targets) {
    return targets.flatMap((target) => [...target.querySelectorAll("input[type=checkbox][name$='[]']:checked:enabled")])
      .map((box) => ({ id: Number(box.value), name: box.closest("label").textContent.trim() }))
  }

  #list(names) {
    return new Intl.ListFormat(document.documentElement.lang || "en", { type: "conjunction" }).format(names)
  }

  #fill(key, values) {
    return Object.entries(values).reduce((text, [name, value]) => text.replace(`%{${name}}`, () => value), this.wordsValue[key])
  }
}
