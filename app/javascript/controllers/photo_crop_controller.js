import { Controller } from "@hotwired/stimulus"
import { framingOf, numbersOf, pictureDrawn, wholeOf, WHOLE } from "controllers/photo_framing"

// Room for a finger on each corner of the frame, and between them to move it by.
const SMALLEST_SHOWN = 100
const SMALLEST_KEPT = 500 / WHOLE
const within = (value, least, most) => Math.min(Math.max(value, least), most)

// Chooses the part of the open photo that its memory shows: a frame over all of it, in a dialog. Its place is held as
// shares of the photo, turned as it stands. See /docs/developer/screens.
export default class extends Controller {
  static targets = ["dialog", "lost", "stage", "whole", "picture", "frame", "use", "status"]
  static values = { words: Object }

  async open() {
    const photo = this.photo = this.element.querySelector("[data-current]")
    const [turn, ...part] = numbersOf(framingOf(photo).value)
    this.turn = turn
    this.found(false)
    this.lostTarget.hidden = true
    this.dispatch("opening", { target: this.dialogTarget })
    try {
      const drawn = await pictureDrawn(await wholeOf(photo), [turn, 0, 0, WHOLE, WHOLE].join(" "))
      if (photo !== this.photo) return // closed meanwhile, and another opened

      await this.drawWhole(drawn)
      this.found(true)
      this.place(part.map((share) => share / WHOLE))
    } catch {
      this.lostTarget.hidden = photo !== this.photo
    }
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
    this.place([0, 0, 1, 1])
  }

  use() {
    const [left, top, width, height] = this.part.map((share) => Math.round(share * WHOLE))
    framingOf(this.photo).value = [this.turn, left, top, Math.min(width, WHOLE - left), Math.min(height, WHOLE - top)].join(" ")
    this.photo.dispatchEvent(new Event("change", { bubbles: true }))
    this.statusTarget.textContent = this.wordsValue.cropped
    this.dispatch("cropped", { target: this.dialogTarget })
  }

  // ---------- dragging ----------

  take(event) {
    if (event.button !== 0) return

    event.preventDefault()
    this.frameTarget.setPointerCapture(event.pointerId)
    const [across, down] = event.target.dataset.corner?.split(" ") ?? []
    this.held = { from: this.pointAt(event), part: this.part, across, down }
  }

  drag(event) {
    if (!this.held) return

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

  letGo() {
    this.held = null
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

  place(part) {
    this.part = part
    ;["left", "top", "width", "height"].forEach((side, n) => { this.frameTarget.style[side] = `${part[n] * 100}%` })
  }
}
