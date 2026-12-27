import { Controller } from "@hotwired/stimulus"

const GRID_FROM = 4

// Four photos or more on a memory's form: a grid of them, a date and place given to those ticked, and descriptions
// written one at a time. Each photo's own fields stay the only ones sent. See /docs/developer/screens.
export default class extends Controller {
  static targets = ["list", "bar", "count", "progress", "stepping", "position", "dating", "all", "fields", "when", "where", "share", "apply", "status"]
  static values = { words: Object }

  connect() {
    this.arrange()
  }

  // Whenever photos come, go or change, and after a refused save puts back what the server drew.
  arrange() {
    this.photos.forEach((photo, index) => this.number(photo, index + 1))
    this.show(this.photos.length < GRID_FROM || this.refused ? "list" : this.current ? "one" : "grid")
  }

  // ---------- one at a time ----------

  describeAll() {
    this.goTo(this.photos.find((photo) => this.undescribed(photo)) ?? this.photos[0])
  }

  open({ target }) {
    this.goTo(target.closest("fieldset"))
  }

  // Sharing needs this photo's description: the form is about to put the cursor there.
  reveal({ detail }) {
    if (this.mode !== "list") this.goTo(detail.photo)
  }

  previous() {
    this.step(-1)
  }

  next() {
    this.step(1)
  }

  // Enter would send the form with the rest still to write.
  nextOnEnter(event) {
    if (this.mode !== "one" || event.isComposing || !event.target.name?.endsWith("[alt_text]")) return

    event.preventDefault()
    this.current === this.photos.at(-1) ? this.done() : this.next()
  }

  done() {
    const last = this.current
    this.setCurrent(null)
    last?.querySelector("[data-photo-open]").focus()
  }

  step(by) {
    const photos = this.photos
    this.goTo(photos.at((photos.indexOf(this.current) + by) % photos.length))
  }

  goTo(photo) {
    this.setCurrent(photo)
    photo.querySelector("input[name$='[alt_text]']").focus()
  }

  setCurrent(photo) {
    this.blocks.forEach((block) => block.toggleAttribute("data-current", block === photo))
    this.arrange()
  }

  // ---------- a date and place for several ----------

  ticked() {
    this.offerDating()
    this.say(this.counted("selected", this.chosen.length))
  }

  tickAll() {
    const tick = this.chosen.length < this.photos.length
    this.photos.forEach((photo) => { this.tickOf(photo).checked = tick })
    this.ticked()
  }

  applyOnEnter(event) {
    if (event.target.type !== "text") return

    event.preventDefault()
    this.apply()
  }

  // A box left blank leaves what each photo has.
  apply() {
    const chosen = this.chosen
    chosen.forEach((photo) => {
      if (this.whenTarget.value.trim()) this.field(photo, "taken_on").value = this.whenTarget.value.trim()
      if (this.whereTarget.value.trim()) this.field(photo, "place").value = this.whereTarget.value.trim()
      this.field(photo, "share_details").checked = this.shareTarget.checked
      this.field(photo, "taken_on").closest("details").open = true
      this.tickOf(photo).checked = false
    })
    this.arrange()
    this.say(this.counted("applied", chosen.length))
    this.allTarget.focus()
  }

  // ---------- showing ----------

  show(mode) {
    this.listTarget.dataset.mode = mode
    this.barTarget.hidden = mode !== "grid"
    this.steppingTarget.hidden = mode !== "one"
    this.datingTarget.hidden = mode !== "grid"
    if (mode === "one") this.positionTarget.textContent = this.fill("position", { number: this.photos.indexOf(this.current) + 1, total: this.photos.length })
    if (mode !== "grid") return

    const left = this.photos.filter((photo) => this.undescribed(photo)).length
    this.progressTarget.textContent = left === 0 ? this.wordsValue.all_described : this.counted("undescribed", left)
    this.photos.forEach((photo, index) => this.caption(photo, index + 1))
    this.offerDating()
  }

  offerDating() {
    const chosen = this.chosen
    const starting = this.fieldsTarget.hidden
    this.countTarget.textContent = chosen.length === 0 ? this.wordsValue.tick_some : this.counted("selected", chosen.length)
    this.allTarget.textContent = this.wordsValue[chosen.length === this.photos.length ? "select_none" : "select_all"]
    this.applyTarget.textContent = this.counted("apply", chosen.length)
    this.fieldsTarget.hidden = chosen.length === 0
    if (!starting || chosen.length === 0) return

    this.whenTarget.value = ""
    this.whereTarget.value = ""
    this.shareTarget.checked = chosen.every((photo) => this.field(photo, "share_details").checked)
  }

  caption(photo, number) {
    const description = this.field(photo, "alt_text").value.trim()
    const details = ["taken_on", "place"].map((name) => this.field(photo, name).value.trim()).filter(Boolean)
    photo.querySelector("[data-photo-meta]").textContent = this.leaving(photo) ? this.wordsValue.removing : details.join(" · ") || this.wordsValue.undated
    photo.querySelector("[data-photo-caption]").textContent = description || this.wordsValue.describe_short
    photo.querySelector("[data-photo-open]").setAttribute("aria-label",
      description ? this.fill("change", { number, description }) : this.fill("describe_one", { number }))
  }

  // One taken out leaves no gap: the errors a save brings back count from the first.
  number(photo, number) {
    photo.querySelector("legend").textContent = this.fill("number", { number })
    this.tickOf(photo).setAttribute("aria-label", this.fill("select", { number }))
    const remove = photo.querySelector("[data-photo-remove]")
    if (remove) remove.textContent = this.fill("remove", { number })
  }

  say(sentence) {
    this.statusTarget.textContent = sentence
  }

  // ---------- the photos ----------

  get blocks() {
    return [...this.listTarget.querySelectorAll("[data-memory-photo], [data-memory-new-photo]")]
  }

  // The empty place offered without script isn't one.
  get photos() {
    return this.blocks.filter((block) => "memoryPhoto" in block.dataset || "photoLost" in block.dataset || block.querySelector("input[type=file]").files.length > 0)
  }

  // The server sent one back: every block shows, so the summary's links lead to what each needs.
  get refused() {
    return this.photos.some((photo) => "photoRefused" in photo.dataset || ("photoLost" in photo.dataset && photo.querySelector("input[type=file]").files.length === 0))
  }

  get current() {
    return this.photos.find((photo) => photo.hasAttribute("data-current"))
  }

  get mode() {
    return this.listTarget.dataset.mode
  }

  get chosen() {
    return this.photos.filter((photo) => this.tickOf(photo).checked)
  }

  tickOf(photo) {
    return photo.querySelector("[data-photo-tick]")
  }

  field(photo, name) {
    return photo.querySelector(`input[name$='[${name}]']:not([type=hidden])`)
  }

  leaving(photo) {
    return Boolean(this.field(photo, "_destroy")?.checked)
  }

  undescribed(photo) {
    return !this.leaving(photo) && this.field(photo, "alt_text").value.trim() === ""
  }

  // ---------- words ----------

  counted(key, count) {
    return this.fill(`${key}_${count === 1 ? "one" : "other"}`, { count })
  }

  fill(key, values) {
    return this.wordsValue[key].replace(/%\{(\w+)\}/g, (_token, name) => values[name])
  }
}
