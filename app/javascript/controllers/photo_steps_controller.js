import { Controller } from "@hotwired/stimulus"
import { copyDate, dateField, dateOf } from "controllers/photo_date"

const WHOLE = 10000
const LONGEST_DRAWN = 1200

// The photos on a form: thumbnails that open larger with their fields, a cover and an order. See /docs/developer/screens.
export default class extends Controller {
  static targets = ["list", "describe", "stepping", "position", "finish", "status", "hint", "several", "previous", "next", "done", "removed", "removedCount", "undo", "undoWhat", "asking", "framer"]
  static values = { words: Object }

  connect() {
    this.arrange()
  }

  // Whenever photos come, go or change, and after a refused save puts back what the server drew.
  arrange() {
    this.showRemoved()
    this.putInOrder()
    this.photos.forEach((photo, index) => this.number(photo, index + 1))
    this.files.forEach((file) => this.showMenu(file, this.fill("more_file", { name: this.nameOf(file) })))
    this.files.forEach((file) => { file.querySelector("[data-photo-name]").textContent = this.nameOf(file) })
    this.media.forEach((photo) => this.writeOut(photo))
    this.photos.forEach((photo) => this.draw(photo).catch(() => {}))
    this.offerDates()
    this.show(this.refused ? "list" : this.current ? "one" : "grid")
  }

  // ---------- one at a time ----------

  describeAll() {
    this.goTo(this.photos.find((photo) => this.undescribed(photo)))
  }

  open({ target }) {
    this.goTo(target.closest("fieldset"))
  }

  // Sharing needs this photo's description, and the form is about to put the cursor there, or it was pressed in the writing.
  reveal({ detail }) {
    if (this.mode === "list") return

    this.goTo(detail.photo)
    this.goBack = detail.goBack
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
    if (event.target !== this.wordsField(this.current)) return

    this.current === this.media.at(-1) ? this.done() : this.next()
  }

  done() {
    const [last, goBack] = [this.current, this.goBack]
    this.setCurrent(null)
    goBack ? goBack() : last?.querySelector("[data-photo-open]").focus()
  }

  // To all the thumbnails, wherever this one was opened from.
  showAll() {
    this.goBack = null
    this.done()
  }

  step(by) {
    const media = this.media
    this.goTo(media.at((media.indexOf(this.current) + by) % media.length))
  }

  goTo(photo) {
    this.setCurrent(photo)
    this.wordsField(photo).focus()
  }

  setCurrent(photo) {
    this.everything.forEach((block) => block.toggleAttribute("data-current", block === photo))
    if (photo) photo.querySelector("[data-photo-details]").open = true
    else this.goBack = null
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
    // It has moved to the front, which takes the focus off its menu.
    photo.querySelector("[aria-haspopup]").focus({ preventScroll: true })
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

  offerMenu(photo, number) {
    const open = Boolean(this.current)
    this.showMenu(photo, this.fill("more", { number }))
    if (this.placeOf(photo)) this.offerPlaces(photo, number, open)
  }

  showMenu(block, label) {
    const menu = block.querySelector("[data-photo-menu]")
    menu.hidden = false
    menu.querySelector("[aria-haspopup]").setAttribute("aria-label", label)
    // Out of sight in an open photo's menu, and passed over by its keys.
    menu.querySelector("[data-place]").setAttribute("aria-disabled", String(Boolean(this.current)))
  }

  // Only a memory's own photos have a cover and an order, not a reflection's.
  offerPlaces(photo, number, open) {
    const item = (name) => photo.querySelector(`[data-photo-do='${name}']`)
    const cover = this.isCover(photo)
    photo.toggleAttribute("data-cover", cover)
    photo.querySelector("[data-photo-cover-mark]").hidden = !cover
    item("cover").textContent = this.wordsValue[cover ? "no_cover" : "use_cover"]
    item("cover").setAttribute("aria-disabled", String(open))
    const first = open || cover || number === 1 || (number === 2 && this.isCover(this.photos[0]))
    ;[item("first"), item("earlier")].forEach((choice) => choice.setAttribute("aria-disabled", String(first)))
    item("later").setAttribute("aria-disabled", String(open || cover || number === this.photos.length))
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
    ;["alt_text", "body", "place"].forEach((name) => { this.field(added, name).value = this.field(photo, name).value })
    copyDate(photo, added)
    this.copyTags(photo, added)
    this.field(added, "body").closest("details").open = this.field(photo, "body").value !== ""
    this.field(added, "share_details").checked = this.field(photo, "share_details").checked
    this.placeOf(added).value = this.placeOf(photo).value
    this.coverOf(added).value = this.coverOf(photo).value
    // One replaced twice stands in for the saved one, whose tags and names it takes on.
    added.querySelector("[data-photo-replaces]").value = photo.dataset.memoryPhoto ?? photo.querySelector("[data-photo-replaces]").value
    this.replacements = (this.replacements ?? new Map()).set(photo, added)
    this.takenOut = [...(this.takenOut ?? []).filter((other) => other !== photo), photo]
    this.dispatch("replaced", { detail: { photo, added } })
    photo.hasAttribute("data-current") ? this.setCurrent(added) : this.arrange()
    this.changed()
    added.querySelector("[aria-haspopup]").focus()
    this.say(this.wordsValue.replaced)
  }

  // Its tags go to the new one as the form is saved, so their line says so already. Only whoever may tag has one.
  copyTags(photo, added) {
    if (!this.field(photo, "tag_words")) return

    const shown = "input[name$='[tag_words_shown]']"
    added.querySelector(shown).value = photo.querySelector(shown).value
    this.field(added, "tag_words").value = this.field(photo, "tag_words").value
    this.field(added, "tag_words").dispatchEvent(new Event("input", { bubbles: true }))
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
    this.say(this.removedWords(this.everything.filter((other) => this.leaving(other))))
  }

  // The last one first. While another is open it opens instead, since only the open one is in view.
  putBack() {
    const open = Boolean(this.current)
    const photo = this.lastOf(this.everything.filter((other) => other.hidden))
    this.setRemoved(photo, false)
    const replacement = this.replacements?.get(photo)
    if (replacement) this.dispatch("replaced", { detail: { photo: replacement, added: photo } })
    replacement?.remove()
    this.replacements?.delete(photo)
    this.leaveOneCover(photo)
    this.dispatch("removed")
    this.changed()
    if (open) this.goTo(photo)
    else (this.mode === "list" ? this.wordsField(photo) : photo.querySelector("[data-photo-open]")).focus()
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
    if (this.coverOf(back) && this.photos.some((photo) => photo !== back && this.isCover(photo))) this.coverOf(back).value = "0"
  }

  // One never saved isn't kept anywhere, so only the others are said to stay.
  removedWords(photos) {
    const replaced = photos.filter((photo) => this.replacements?.has(photo))
    const counts = [["removed", photos.length - replaced.length], ["replaced", replaced.length]]
    const said = counts.filter(([, count]) => count > 0).map(([key, count]) => this.counted(key, count))
    if (photos.some((photo) => !this.isFile(photo) && this.field(photo, "_destroy"))) said.push(this.wordsValue.removed_stay)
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
    this.everything.forEach((photo) => { photo.hidden = this.leaving(photo) && (photo.disabled || !refused) })
    const removed = this.everything.filter((photo) => photo.hidden)
    this.removedTarget.hidden = removed.length === 0
    this.removedCountTarget.textContent = this.removedWords(removed)
    this.undoWhatTarget.textContent = this.wordsValue[this.replacements?.has(this.lastOf(removed)) ? "undo_replacing" : "undo_what"]
  }

  // Script fills the fields silently, and a page that refreshes itself keeps only a form it knows was changed.
  changed() {
    this.element.dispatchEvent(new Event("change", { bubbles: true }))
  }

  // ---------- turning ----------

  // A quarter to the right, what was cut from it turning too. Its file stays as it is: see Photo::Framing.
  async turn() {
    const photo = this.current
    const field = this.framingOf(photo)
    const [turn, left, top, width, height] = this.numbersOf(field.value)
    field.value = [(turn + 90) % 360, WHOLE - top - height, left, height, width].join(" ")
    this.changed()
    try {
      await this.draw(photo)
      this.say(this.fill("turned", { number: (turn + 90) % 360 }))
    } catch {
      field.value = this.drawnAs(photo)
      this.say(this.wordsValue.turn_failed)
    }
  }

  // As its field says, which after a refused save may not be how the server drew it.
  async draw(photo) {
    const framing = this.framingOf(photo)?.value
    if (!framing || framing === this.drawnAs(photo) || !this.framable(photo)) return

    const canvas = this.framed(await this.wholeOf(photo), this.numbersOf(framing))
    const drawn = await new Promise((resolve) => canvas.toBlob(resolve, "image/webp", 0.9))
    if (framing !== this.framingOf(photo).value) return

    const picture = this.pictureOf(photo)
    const before = this.drawings?.get(photo)
    picture.src = URL.createObjectURL(drawn)
    this.drawings = (this.drawings ?? new Map()).set(photo, { framing, src: picture.src })
    if (before) URL.revokeObjectURL(before.src)
    await picture.decode()
    this.dispatch("replaced", { detail: { photo, added: photo } })
  }

  framed(image, [turn, left, top, width, height]) {
    const sides = [image.naturalWidth, image.naturalHeight]
    const [across, down] = turn % 180 === 0 ? sides : sides.toReversed()
    const cut = [width * across, height * down].map((side) => side / WHOLE)
    const scale = Math.min(1, LONGEST_DRAWN / Math.max(...cut))
    const canvas = Object.assign(document.createElement("canvas"), { width: Math.round(cut[0] * scale), height: Math.round(cut[1] * scale) })
    const pen = canvas.getContext("2d")
    pen.scale(scale, scale)
    pen.translate(across / 2 - (left * across) / WHOLE, down / 2 - (top * down) / WHOLE)
    pen.rotate((turn * Math.PI) / 180)
    pen.drawImage(image, -sides[0] / 2, -sides[1] / 2)
    return canvas
  }

  // The file just chosen, or the saved photo with nothing cut from it.
  async wholeOf(photo) {
    const file = photo.querySelector("input[type=file]")?.files[0]
    const image = new Image()
    image.src = file ? URL.createObjectURL(file) : this.framingOf(photo).dataset.whole
    try {
      await image.decode()
    } finally {
      if (file) URL.revokeObjectURL(image.src)
    }
    return image
  }

  // Not one the browser can't draw, nor one of someone else's.
  framable(photo) {
    const undrawn = photo.querySelector("[data-photo-undrawn]")
    return Boolean(this.framingOf(photo) && this.pictureOf(photo) && (!undrawn || undrawn.hidden) && (this.framingOf(photo).dataset.whole || photo.querySelector("input[type=file]")?.files[0]))
  }

  // How the picture now showing is framed: as it was last drawn here, or else by the server.
  drawnAs(photo) {
    const drawn = this.drawings?.get(photo)
    return drawn?.src === this.pictureOf(photo).src ? drawn.framing : (this.framingOf(photo).dataset.drawn ?? "")
  }

  numbersOf(framing) {
    return framing ? framing.split(" ").map(Number) : [0, 0, 0, WHOLE, WHOLE]
  }

  framingOf(photo) {
    return photo.querySelector("[data-photo-framing]")
  }

  pictureOf(photo) {
    return photo.querySelector("[data-photo-side] img")
  }

  // ---------- showing ----------

  show(mode) {
    this.listTarget.dataset.mode = mode
    this.steppingTarget.hidden = this.finishTarget.hidden = mode !== "one"
    this.severalTargets.forEach((button) => { button.hidden = this.media.length < 2 })
    this.framerTargets.forEach((button) => { button.hidden = !this.current || !this.framable(this.current) })
    this.leadOn()
    this.offerDescribing(mode)
    if (this.hasHintTarget) this.hintTarget.hidden = mode !== "grid" || this.photos.length < 2
    if (mode === "one") this.positionTarget.textContent = this.fill("position", { number: this.media.indexOf(this.current) + 1, total: this.media.length })
    if (mode !== "grid") return

    this.photos.forEach((photo, index) => this.caption(photo, index + 1))
    this.files.forEach((file) => this.captionFile(file))
  }

  // The main button goes to the next photo until there is none. At either end a step goes grey, not away, so that
  // pressing Next twice never lands on Previous; Done stands apart from both.
  leadOn() {
    const last = this.current === this.media.at(-1)
    for (const [button, main] of [[this.nextTarget, !last], [this.doneTarget, last]]) {
      button.classList.toggle("btn-primary", main)
      button.classList.toggle("btn-secondary", !main)
    }
    this.previousTarget.disabled = this.current === this.media[0]
    this.nextTarget.disabled = last
    this.doneTarget.classList.toggle("ms-auto", this.media.length > 1)
  }

  // One alone is as quickly opened by pressing it.
  offerDescribing(mode) {
    const left = this.photos.filter((photo) => this.undescribed(photo)).length
    this.describeTarget.hidden = mode !== "grid" || left === 0 || this.photos.length < 2
    this.describeTarget.textContent = this.counted(left < this.photos.length ? "describe_more" : "describe", left)
  }

  caption(photo, number) {
    const description = this.field(photo, "alt_text").value.trim()
    photo.querySelector("[data-photo-words]").textContent = description
    photo.querySelector("[data-photo-meta]").textContent = this.detailsOf(photo)
    photo.querySelector("[data-photo-needs-words]").hidden = Boolean(description)
    photo.querySelector("[data-photo-open]").setAttribute("aria-label",
      description ? this.fill("change", { number, description }) : this.fill("describe_photo", { number }))
  }

  // A caption can wait, so a file goes by its name until it has one.
  captionFile(file) {
    const [name, words] = [this.nameOf(file), this.wordsField(file).value.trim()]
    file.querySelector("[data-photo-words]").textContent = words || name
    file.querySelector("[data-photo-meta]").textContent = this.detailsOf(file)
    file.querySelector("[data-photo-open]").setAttribute("aria-label", this.fill("open_file", { name: words ? `${name}: ${words}` : name }))
  }

  detailsOf(photo) {
    return [dateOf(photo), this.field(photo, "place").value.trim()].filter(Boolean).join(" · ")
  }

  // One taken out leaves no gap: the errors a save brings back count from the first.
  number(photo, number) {
    photo.querySelector("legend").textContent = this.fill("number", { number })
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
    const photo = target.closest("fieldset[data-memory-photo], fieldset[data-memory-new-photo], fieldset[data-memory-file]")
    if (target.closest("[data-moment]")) this.given = [...(this.given ?? []).filter((other) => other !== photo), photo]
    this.writeOut(photo)
    this.offerDates()
  }

  // ---------- a date already given ----------

  // Only to one with no date at all, so it never takes the place of one.
  offerDates() {
    const dated = this.dated
    this.media.forEach((photo) => {
      const from = dateOf(photo) ? undefined : this.dateFor(photo, dated)
      const button = photo.querySelector("[data-date-offer]")
      button.hidden = !from
      button.textContent = from ? this.fill("use_date", { date: dateOf(from) }) : ""
    })
  }

  // The last one given that is still there, or else the nearest before it.
  dateFor(photo, dated = this.dated) {
    const given = this.given?.findLast((other) => dated.includes(other))
    if (given) return given

    const before = this.media.slice(0, this.media.indexOf(photo))
    return dated.findLast((other) => before.includes(other))
  }

  useDate({ currentTarget }) {
    const photo = currentTarget.closest("fieldset")
    copyDate(this.dateFor(photo), photo)
    ;["input", "change"].forEach((type) => dateField(photo).dispatchEvent(new Event(type, { bubbles: true })))
    dateField(photo).focus()
    this.say(this.fill("date_used", { date: dateOf(photo) }))
  }

  writeOut(photo) {
    this.offerSharing(photo)
    this.showAsSeen(photo)
  }

  // What others will read under it: the words for this memory or else its own, then when and where if they are shown.
  showAsSeen(photo) {
    const words = [this.field(photo, "body"), this.wordsField(photo)].map((field) => field?.value.trim()).find(Boolean)
    photo.querySelector("[data-photo-seen-words]").textContent = words ?? ""
    photo.querySelector("[data-photo-seen-details]").textContent = this.field(photo, "share_details").checked ? this.detailsOf(photo) : ""
  }

  // ---------- the photos ----------

  get blocks() {
    return [...this.listTarget.querySelectorAll("[data-memory-photo], [data-memory-new-photo]")]
  }

  get files() {
    return [...this.element.querySelectorAll("[data-memory-file]")]
  }

  get everything() {
    return [...this.blocks, ...this.files]
  }

  // What is staying, in the order it is stepped through.
  get media() {
    return [...this.photos, ...this.files.filter((file) => !this.leaving(file))]
  }

  get dated() {
    return this.media.filter((photo) => /^\d{4}$/.test(dateField(photo).value.trim()))
  }

  isFile(block) {
    return "memoryFile" in block.dataset
  }

  nameOf(file) {
    return file.querySelector("legend").textContent.trim()
  }

  // A photo's description or a file's caption.
  wordsField(block) {
    return block.querySelector("input[name$='[alt_text]'], [data-file-caption]")
  }

  // The empty place offered without script isn't one.
  get photos() {
    return this.blocks.filter((block) => !this.leaving(block)).filter((block) => "memoryPhoto" in block.dataset || "photoId" in block.dataset || "photoLost" in block.dataset || block.querySelector("input[type=file]").files.length > 0)
  }

  // The server sent one back: every block shows, so the summary's links lead to what each needs.
  get refused() {
    return this.media.some((photo) => "photoRefused" in photo.dataset || ("photoLost" in photo.dataset && photo.querySelector("input[type=file]").files.length === 0))
  }

  get current() {
    return this.media.find((photo) => photo.hasAttribute("data-current"))
  }

  get mode() {
    return this.listTarget.dataset.mode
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
