import { Controller } from "@hotwired/stimulus"

// Fewer are as quickly dated one by one.
const TICKS_FROM = 4

// The photos on a form: thumbnails that open larger with their fields, a cover, an order, and one date and place for
// those ticked. Each photo's own fields are the only ones sent. See /docs/developer/screens.
export default class extends Controller {
  static targets = ["list", "describe", "count", "stepping", "position", "finish", "dating", "all", "fields", "when", "where", "share", "apply", "status", "hint", "several", "previous", "next", "done", "removed", "removedCount", "undo", "undoWhat", "asking"]
  static values = { words: Object }

  connect() {
    this.arrange()
  }

  // Whenever photos come, go or change, and after a refused save puts back what the server drew.
  arrange() {
    this.showRemoved()
    this.putInOrder()
    this.photos.forEach((photo, index) => this.number(photo, index + 1))
    this.photos.forEach((photo) => this.writeOut(photo))
    this.show(this.refused ? "list" : this.current ? "one" : "grid")
  }

  // ---------- one at a time ----------

  describeAll() {
    this.goTo(this.photos.find((photo) => this.undescribed(photo)))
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

  // Enter would send the whole memory. In a photo's other boxes it does nothing.
  nextOnEnter(event) {
    if (this.mode !== "one" || event.isComposing || !event.target.matches("input[type=text]")) return

    event.preventDefault()
    if (!event.target.name.endsWith("[alt_text]")) return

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
    if (photo) photo.querySelector("[data-photo-details]").open = true
    this.arrange()
  }

  // ---------- the cover and the order ----------

  // One at most, shown at once as the page will show it: large, before the others, which keep their places.
  chooseCover({ currentTarget }) {
    const photo = currentTarget.closest("fieldset")
    const chosen = !this.isCover(photo)
    if (this.photos.some((other) => !this.placeOf(other).value)) this.keepPlaces()
    this.blocks.forEach((other) => { this.coverOf(other).value = chosen && other === photo ? "1" : "0" })
    this.arrange()
    // It has moved to the front, which takes the focus off whatever was pressed.
    const pressed = this.mode === "grid" ? photo.querySelector("[aria-haspopup]") : currentTarget
    pressed.focus({ preventScroll: true })
    photo.scrollIntoView({ block: "nearest" })
    this.changed()
    this.say(this.wordsValue[chosen ? "cover_chosen" : "cover_off"])
  }

  moveEarlier({ currentTarget }) {
    this.move(currentTarget, -1)
  }

  moveLater({ currentTarget }) {
    this.move(currentTarget, 1)
  }

  // First after the cover. Those before it go round it, as one neighbour does.
  moveFirst({ currentTarget }) {
    if (currentTarget.getAttribute("aria-disabled") === "true") return

    const photo = currentTarget.closest("fieldset")
    const before = this.photos.slice(0, this.photos.indexOf(photo)).filter((other) => !this.isCover(other))
    photo.after(...before)
    this.moved(photo)
    photo.scrollIntoView({ block: "nearest" })
  }

  // The neighbour goes round it, so the photo and the focus in its menu stay put.
  move(item, by) {
    const photo = item.closest("fieldset")
    const neighbour = this.photos[this.photos.indexOf(photo) + by]
    if (!neighbour || this.isCover(neighbour) || item.getAttribute("aria-disabled") === "true") return

    by < 0 ? photo.after(neighbour) : photo.before(neighbour)
    this.moved(photo)
  }

  // It takes the place of the one it is let go on, which makes room on the side it came from.
  dropped({ detail: { photo, onto } }) {
    const photos = this.photos
    if (!photos.includes(photo) || !photos.includes(onto)) return

    photos.indexOf(photo) < photos.indexOf(onto) ? onto.after(photo) : onto.before(photo)
    this.moved(photo)
  }

  moved(photo) {
    this.keepPlaces()
    this.arrange()
    this.changed()
    this.say(this.fill("moved", { number: this.photos.indexOf(photo) + 1, total: this.photos.length }))
  }

  // Removed ones keep a place too, to come back to.
  keepPlaces() {
    this.blocks.forEach((photo, index) => { this.placeOf(photo).value = index + 1 })
  }

  // The cover, then the places given: after a refused save the server draws the photos it has before those being added.
  putInOrder() {
    const photos = this.photos
    const place = (photo) => (this.isCover(photo) ? 0 : Number(this.placeOf(photo)?.value) || Infinity)
    const sorted = [...photos].sort((one, other) => (place(one) === place(other) ? 0 : place(one) - place(other)))
    if (sorted.every((photo, index) => photo === photos[index])) return

    photos[0].before(sorted[0])
    sorted.reduce((before, photo) => (before.after(photo), photo))
  }

  // Only a memory's own photos have the menu, not a reflection's.
  offerMenu(photo, number) {
    const menu = photo.querySelector("[data-photo-menu]")
    if (!menu) return

    const item = (name) => menu.querySelector(`[data-photo-do='${name}']`)
    menu.hidden = false
    menu.querySelector("[aria-haspopup]").setAttribute("aria-label", this.fill("more", { number }))
    const cover = this.isCover(photo)
    photo.toggleAttribute("data-cover", cover)
    photo.querySelector("[data-photo-cover-mark]").hidden = !cover
    item("cover").textContent = this.wordsValue[cover ? "no_cover" : "use_cover"]
    photo.querySelector("[data-photo-cover-tick]").checked = cover
    const first = cover || number === 1 || (number === 2 && this.isCover(this.photos[0]))
    ;[item("first"), item("earlier")].forEach((choice) => choice.setAttribute("aria-disabled", String(first)))
    item("later").setAttribute("aria-disabled", String(cover || number === this.photos.length))
  }

  isCover(photo) {
    return this.coverOf(photo)?.value === "1"
  }

  coverOf(photo) {
    return photo.querySelector("[data-photo-cover]")
  }

  placeOf(photo) {
    return photo.querySelector("[data-photo-place]")
  }

  // ---------- replacing ----------

  // Its tags and names may not fit the new one, so whoever replaces it is told they go there.
  replace({ currentTarget }) {
    this.replacing = currentTarget.closest("fieldset")
    if (!("photoCarries" in this.replacing.dataset)) return this.chooseReplacement()

    this.replacing.querySelector("[aria-haspopup]").focus()
    this.dispatch("asking", { target: this.askingTarget })
  }

  // A file field of its own: the form's chooser takes several, of any kind.
  chooseReplacement() {
    const photo = this.replacing
    const { accept } = this.element.querySelector("[data-memory-form-target='photoTemplate']").content.querySelector("input[type=file]")
    const picker = Object.assign(document.createElement("input"), { type: "file", accept, hidden: true })
    picker.dataset.photoReplacement = ""
    picker.addEventListener("change", (event) => {
      event.stopPropagation()
      picker.remove()
      this.putInPlaceOf(photo, picker.files)
    })
    this.element.querySelector("[data-photo-replacement]")?.remove()
    this.element.append(picker)
    picker.click()
  }

  // The new one comes in as any photo chosen does, once the old one has made room for it, and takes its place and words.
  putInPlaceOf(photo, files) {
    const before = this.blocks
    this.keepPlaces()
    this.setRemoved(photo, true)
    this.element.toggleAttribute("data-replacing", true)
    const chooser = this.element.querySelector("[data-memory-form-target='picker']")
    chooser.files = files
    chooser.dispatchEvent(new Event("input"))
    const added = this.blocks.find((block) => !before.includes(block))
    if (added) this.replaced(photo, added)
    else this.setRemoved(photo, false)
    this.element.removeAttribute("data-replacing")
    this.dispatch("removed")
  }

  replaced(photo, added) {
    ;["alt_text", "body", "taken_on", "place"].forEach((name) => { this.field(added, name).value = this.field(photo, name).value })
    this.field(added, "body").closest("details").open = this.field(photo, "body").value !== ""
    this.field(added, "share_details").checked = this.field(photo, "share_details").checked
    this.placeOf(added).value = this.placeOf(photo).value
    this.coverOf(added).value = this.coverOf(photo).value
    // One replaced twice stands in for the saved one, whose tags and names it takes on.
    added.querySelector("[data-photo-replaces]").value = photo.dataset.memoryPhoto ?? photo.querySelector("[data-photo-replaces]").value
    this.replacements = (this.replacements ?? new Map()).set(photo, added)
    this.takenOut = [...(this.takenOut ?? []).filter((other) => other !== photo), photo]
    this.dispatch("replaced", { detail: { photo, added } })
    this.arrange()
    this.changed()
    added.querySelector("[aria-haspopup]").focus()
    this.say(this.wordsValue.replaced)
  }

  // ---------- removing ----------

  // Out of sight at once and out of the memory when the form is saved. One still being added is only left unsent.
  remove({ currentTarget }) {
    const photo = currentTarget.closest("fieldset")
    this.takenOut = [...(this.takenOut ?? []).filter((other) => other !== photo), photo]
    this.setRemoved(photo, true)
    this.setCurrent(null)
    this.dispatch("removed")
    this.changed()
    // After a refused save a saved photo stays in view, with its box ticked.
    const next = photo.hidden ? this.undoTarget : this.field(photo, "_destroy")
    next.focus()
    this.say(this.removedWords(this.blocks.filter((other) => this.leaving(other))))
  }

  // The last one first.
  putBack() {
    const photo = this.lastOf(this.blocks.filter((other) => other.hidden))
    this.setRemoved(photo, false)
    const replacement = this.replacements?.get(photo)
    if (replacement) this.dispatch("replaced", { detail: { photo: replacement, added: photo } })
    replacement?.remove()
    this.replacements?.delete(photo)
    this.leaveOneCover(photo)
    this.dispatch("removed")
    this.changed()
    const back = this.mode === "list" ? this.field(photo, "alt_text") : photo.querySelector("[data-photo-open]")
    back.focus()
    this.say(this.wordsValue.put_back)
  }

  // Chosen again from Your photos, one taken out comes back as it was, beside any put in its place.
  bringBack({ detail: { photo } }) {
    this.setRemoved(photo, false)
    this.replacements?.delete(photo)
    this.leaveOneCover(photo)
    this.say(this.wordsValue.put_back)
  }

  // Another may have been made the cover meanwhile.
  leaveOneCover(back) {
    if (this.photos.some((photo) => photo !== back && this.isCover(photo))) this.coverOf(back).value = "0"
  }

  // One never saved isn't kept anywhere, so only the others are said to stay.
  removedWords(photos) {
    const replaced = photos.filter((photo) => this.replacements?.has(photo))
    const counts = [["removed", photos.length - replaced.length], ["replaced", replaced.length]]
    const said = counts.filter(([, count]) => count > 0).map(([key, count]) => this.counted(key, count))
    if (photos.some((photo) => this.field(photo, "_destroy"))) said.push(this.wordsValue.removed_stay)
    return said.join(" ")
  }

  // The one Undo brings back: the last taken out.
  lastOf(removed) {
    return this.takenOut?.findLast((photo) => removed.includes(photo)) ?? removed.at(-1)
  }

  setRemoved(photo, removed) {
    const saved = this.field(photo, "_destroy")
    if (saved) saved.checked = removed
    else photo.disabled = removed
    photo.toggleAttribute("data-removed", removed)
  }

  // From the fields themselves, so it is right after a refused save or a page brought back by the browser too.
  showRemoved() {
    const refused = this.refused
    this.blocks.forEach((photo) => { photo.hidden = this.leaving(photo) && (photo.disabled || !refused) })
    const removed = this.blocks.filter((photo) => photo.hidden)
    this.removedTarget.hidden = removed.length === 0
    this.removedCountTarget.textContent = this.removedWords(removed)
    this.undoWhatTarget.textContent = this.wordsValue[this.replacements?.has(this.lastOf(removed)) ? "undo_replacing" : "undo_what"]
  }

  // Script fills the fields silently, and a page that refreshes itself keeps only a form it knows was changed.
  changed() {
    this.element.dispatchEvent(new Event("change", { bubbles: true }))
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
    this.steppingTarget.hidden = this.finishTarget.hidden = mode !== "one"
    this.severalTargets.forEach((button) => { button.hidden = this.photos.length < 2 })
    this.leadOn()
    this.offerTicks(mode)
    this.offerDescribing(mode)
    if (this.hasHintTarget) this.hintTarget.hidden = mode !== "grid" || this.photos.length < 2
    if (mode === "one") this.positionTarget.textContent = this.fill("position", { number: this.photos.indexOf(this.current) + 1, total: this.photos.length })
    if (mode !== "grid") return

    this.photos.forEach((photo, index) => this.caption(photo, index + 1))
    this.offerDating()
  }

  // The main button goes to the next photo until there is none. At either end a step goes grey, not away, so that
  // pressing Next twice never lands on Previous; Done stands apart from both.
  leadOn() {
    const last = this.current === this.photos.at(-1)
    for (const [button, main] of [[this.nextTarget, !last], [this.doneTarget, last]]) {
      button.classList.toggle("btn-primary", main)
      button.classList.toggle("btn-secondary", !main)
    }
    this.previousTarget.disabled = this.current === this.photos[0]
    this.nextTarget.disabled = last
    this.doneTarget.classList.toggle("ms-auto", this.photos.length > 1)
  }

  // One alone is as quickly opened by pressing it.
  offerDescribing(mode) {
    const left = this.photos.filter((photo) => this.undescribed(photo)).length
    this.describeTarget.hidden = mode !== "grid" || left === 0 || this.photos.length < 2
    this.describeTarget.textContent = this.counted(left < this.photos.length ? "describe_more" : "describe", left)
  }

  offerTicks(mode) {
    const enough = this.photos.length >= TICKS_FROM
    this.listTarget.toggleAttribute("data-ticks", enough)
    this.datingTarget.hidden = mode !== "grid" || !enough
    if (!enough) this.chosen.forEach((photo) => { this.tickOf(photo).checked = false })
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
    photo.querySelector("[data-photo-meta]").textContent = this.detailsOf(photo)
    photo.querySelector("[data-photo-needs-words]").hidden = Boolean(description)
    photo.querySelector("[data-photo-open]").setAttribute("aria-label",
      description ? this.fill("change", { number, description }) : this.fill("describe_photo", { number }))
  }

  detailsOf(photo) {
    return ["taken_on", "place"].map((name) => this.field(photo, name).value.trim()).filter(Boolean).join(" · ")
  }

  // One taken out leaves no gap: the errors a save brings back count from the first.
  number(photo, number) {
    photo.querySelector("legend").textContent = this.fill("number", { number })
    this.tickOf(photo).setAttribute("aria-label", this.fill("select", { number }))
    const remove = photo.querySelector("[data-photo-remove]")
    if (remove) remove.textContent = this.fill("remove", { number })
    this.offerMenu(photo, number)
  }

  say(sentence) {
    this.statusTarget.textContent = sentence
  }

  // Nothing to show until there is a date or a place. One already ticked stays, to be unticked.
  offerSharing(photo) {
    photo.querySelector("[data-photo-share]").hidden = !this.detailsOf(photo) && !this.field(photo, "share_details").checked
  }

  written({ target }) {
    this.writeOut(target.closest("fieldset"))
  }

  writeOut(photo) {
    this.offerSharing(photo)
    this.showAsSeen(photo)
  }

  // What others will read under it: the words for this memory or else its own, then when and where if they are shown.
  showAsSeen(photo) {
    const words = ["body", "alt_text"].map((name) => this.field(photo, name).value.trim()).find(Boolean)
    photo.querySelector("[data-photo-seen-words]").textContent = words ?? ""
    photo.querySelector("[data-photo-seen-details]").textContent = this.field(photo, "share_details").checked ? this.detailsOf(photo) : ""
  }

  // ---------- the photos ----------

  get blocks() {
    return [...this.listTarget.querySelectorAll("[data-memory-photo], [data-memory-new-photo]")]
  }

  // The empty place offered without script isn't one.
  get photos() {
    return this.blocks.filter((block) => !this.leaving(block)).filter((block) => "memoryPhoto" in block.dataset || "photoId" in block.dataset || "photoLost" in block.dataset || block.querySelector("input[type=file]").files.length > 0)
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
    return photo.disabled || Boolean(this.field(photo, "_destroy")?.checked)
  }

  undescribed(photo) {
    return this.field(photo, "alt_text").value.trim() === ""
  }

  // ---------- words ----------

  counted(key, count) {
    return this.fill(`${key}_${count === 1 ? "one" : "other"}`, { count })
  }

  fill(key, values) {
    return this.wordsValue[key].replace(/%\{(\w+)\}/g, (_token, name) => values[name])
  }
}
