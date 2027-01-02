import { Controller } from "@hotwired/stimulus"
import { framingNow, framingOf, numbersOf, pictureDrawn, wholeOf, WHOLE } from "controllers/photo_framing"

// Room for a finger on each corner of the frame, and one between them to move it by: three of 44 pixels.
const SMALLEST_SHOWN = 132
const SMALLEST_KEPT = 500 / WHOLE
const STEP = 0.05
const within = (value, least, most) => Math.min(Math.max(value, least), most)

// Chooses the part of the open photo that its memory shows: a frame over all of it, in a dialog. Its place is held as
// shares of the photo, turned as it stands. See /docs/developer/screens.
export default class extends Controller {
  static targets = ["dialog", "loading", "lost", "stage", "view", "whole", "zoom", "picture", "frame", "use", "status", "placed"]
  static values = { words: Object }

  async open() {
    const photo = this.photo = this.element.querySelector("[data-current]")
    const [turn, ...part] = numbersOf(framingNow(photo))
    this.turn = turn
    this.found(false)
    this.lostTarget.hidden = true
    this.dispatch("opening", { target: this.dialogTarget })
    this.loadingTarget.hidden = false
    try {
      const drawn = await pictureDrawn(await wholeOf(photo), [turn, 0, 0, WHOLE, WHOLE].join(" "))
      if (photo !== this.photo) return // closed meanwhile, and another opened

      await this.drawWhole(drawn)
      this.loadingTarget.hidden = true
      this.found(true)
      this.show(part.map((share) => share / WHOLE))
    } catch {
      if (photo !== this.photo) return

      this.loadingTarget.hidden = true
      this.lostTarget.hidden = false
    }
  }

  // The page redraws itself when someone joins, and would draw this empty again.
  stay(event) {
    if (this.isOpen) event.preventDefault()
  }

  get isOpen() {
    return Boolean(this.dialogTarget.querySelector("dialog[open]"))
  }

  async drawWhole(drawn) {
    URL.revokeObjectURL(this.pictureTarget.src)
    this.pictureTarget.src = URL.createObjectURL(drawn)
    await this.pictureTarget.decode()
  }

  found(found) {
    this.stageTarget.hidden = !found
    this.useTarget.disabled = !found
  }

  startOver() {
    this.show([0, 0, 1, 1])
  }

  // With all of the photo in view, or as near as a small frame needs to be taken hold of.
  show(part) {
    this.fit()
    const needed = Math.max(SMALLEST_SHOWN / (part[2] * this.fitted.width), SMALLEST_SHOWN / (part[3] * this.fitted.height))
    this.zoomTarget.value = part[2] === 1 && part[3] === 1 ? 100 : Math.ceil(needed * 10) * 10
    this.enlarge()
    this.place(part)
  }

  // A phone turned, or a window made smaller, with the crop as it was.
  refit() {
    if (!this.isOpen || this.stageTarget.hidden) return

    this.fit()
    this.enlarge()
    this.place(this.part)
  }

  fit() {
    Object.assign(this.pictureTarget.style, { width: "", maxWidth: "", maxHeight: "" })
    this.viewTarget.style.height = ""
    // Not its box on the screen, which is smaller while the dialog opens.
    this.fitted = { width: this.pictureTarget.offsetWidth, height: this.pictureTarget.offsetHeight }
    this.viewTarget.style.height = `${this.fitted.height}px`
  }

  // The photo grows under the frame, which stays as large as it was and so holds less of it.
  zoom() {
    const before = this.enlarged
    this.enlarge()
    const [left, top, ...sides] = this.part
    const held = sides.map((side) => within((side * before) / this.enlarged, SMALLEST_KEPT, 1))
    const starts = [left, top].map((start, way) => within(start + (sides[way] - held[way]) / 2, 0, 1 - held[way]))
    this.place([...starts, ...held])
  }

  enlarge() {
    this.enlarged = this.zoomTarget.value / 100
    this.zoomTarget.setAttribute("aria-valuetext", `${this.zoomTarget.value}%`)
    Object.assign(this.pictureTarget.style, { width: `${this.fitted.width * this.enlarged}px`, maxWidth: "none", maxHeight: "none" })
  }

  use() {
    const [left, top, width, height] = this.part.map((share) => Math.round(share * WHOLE))
    framingOf(this.photo).value = [this.turn, left, top, Math.min(width, WHOLE - left), Math.min(height, WHOLE - top)].join(" ")
    this.photo.dispatchEvent(new Event("change", { bubbles: true }))
    // Behind the open dialog it wouldn't be heard.
    const said = () => { this.statusTarget.textContent = this.wordsValue.cropped }
    this.dialogTarget.querySelector("dialog").addEventListener("close", said, { once: true })
    this.dispatch("cropped", { target: this.dialogTarget })
  }

  // ---------- dragging ----------

  take(event) {
    if (event.button !== 0 || this.held) return

    event.preventDefault()
    this.frameTarget.setPointerCapture(event.pointerId)
    const [across, down] = event.target.dataset.corner?.split(" ") ?? []
    this.held = { finger: event.pointerId, from: this.pointAt(event), part: this.part, across, down }
  }

  drag(event) {
    if (event.pointerId !== this.held?.finger) return

    const { from, part: [left, top, width, height], across, down } = this.held
    const [x, y] = this.pointAt(event)
    const shown = this.wholeTarget.getBoundingClientRect()
    const [start, wide] = this.dragged(left, width, x - from[0], shown.width, across)
    const [above, high] = this.dragged(top, height, y - from[1], shown.height, down)
    this.place([start, above, wide, high])
  }

  pointAt({ clientX, clientY }) {
    const shown = this.wholeTarget.getBoundingClientRect()
    return [(clientX - shown.left) / shown.width, (clientY - shown.top) / shown.height]
  }

  letGo({ pointerId }) {
    if (pointerId === this.held?.finger) this.held = null
  }

  // Along one way: where the frame starts and how long it is, moved whole or by the side held.
  dragged(start, length, by, shown, side) {
    const least = Math.min(length, Math.max(SMALLEST_KEPT, SMALLEST_SHOWN / shown))
    const end = start + length
    if (!side) return [within(start + by, 0, 1 - length), length]
    if (side === "left" || side === "top") {
      const moved = within(start + by, 0, end - least)
      return [moved, end - moved]
    }
    return [start, within(end + by, start + least, 1) - start]
  }

  // ---------- with buttons ----------

  // A step one way for one of its left, top, width and height. One that reaches the edge as it grows moves back from it.
  nudge({ params: { side, by } }) {
    const part = [...this.part]
    const way = side % 2
    const step = (by * STEP) / this.enlarged
    if (side < 2) part[way] = within(part[way] + step, 0, 1 - part[way + 2])
    else {
      part[side] = within(part[side] + step, SMALLEST_KEPT, 1)
      part[way] = Math.min(part[way], 1 - part[side])
    }
    this.place(part)
    this.placedTarget.textContent = this.wordsValue[["across", "below", "wide", "tall"][side]].replace("%{percent}", Math.round(part[side] * 100))
  }

  place(part) {
    this.part = part
    ;["left", "top", "width", "height"].forEach((side, n) => { this.frameTarget.style[side] = `${part[n] * 100}%` })
    this.follow()
  }

  // What is zoomed past the edges comes into view as the frame reaches it.
  follow() {
    const [view, frame] = [this.viewTarget, this.frameTarget]
    const seen = (from, start, length, room) => (length > room ? start + (length - room) / 2 : within(from, start + length - room, start))
    view.scrollLeft = seen(view.scrollLeft, frame.offsetLeft, frame.offsetWidth, view.clientWidth)
    view.scrollTop = seen(view.scrollTop, frame.offsetTop, frame.offsetHeight, view.clientHeight)
  }
}
