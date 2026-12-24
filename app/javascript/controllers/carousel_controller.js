import { Controller } from "@hotwired/stimulus"

// How much of a slide has to show before its links can be reached.
const IN_VIEW = 0.05

export default class extends Controller {
  static targets = ["track", "dots", "pause", "status"]
  // index is ours, not an option: Turbo's copy of the page keeps it for the Back button.
  static values = {
    loop: { type: Boolean, default: true },
    autoplay: { type: Number, default: 0 },
    index: { type: Number, default: 0 }
  }

  connect() {
    this._index = this.indexValue
    this._reduced = window.matchMedia("(prefers-reduced-motion: reduce)").matches
    if (this._reduced) this._setPauseUi(false)
    this._playing = false
    this._suspended = false
    if (this.autoplayValue > 0 && !this._reduced && !this._wasPaused) this.play()
    this._announce()

    this._slidesInView = new IntersectionObserver(() => this._reachSlidesInView(),
      { root: this.element, threshold: IN_VIEW })
    this._watchSlides()

    this._keepSpokenState = this._keepSpokenState.bind(this)
    this._redraw = this._redraw.bind(this)
    this.element.addEventListener("turbo:before-morph-element", this._keepSpokenState)
    this.element.addEventListener("turbo:morph-element", this._redraw)
  }

  disconnect() {
    this._stop()
    this._slidesInView.disconnect()
    this.element.removeEventListener("turbo:before-morph-element", this._keepSpokenState)
    this.element.removeEventListener("turbo:morph-element", this._redraw)
  }

  next() { this._go(this._index + 1) }
  prev() { this._go(this._index - 1) }
  goTo({ params: { index } }) { this._go(index) }

  toggle() { this._playing ? this.pause() : this.play() }

  play() {
    if (this.autoplayValue <= 0) return
    this._stop()
    this._playing = true
    this._timer = setInterval(() => this.next(), this.autoplayValue)
    this._setPauseUi(true)
    if (this.hasStatusTarget) this.statusTarget.setAttribute("aria-live", "off")
  }

  pause() {
    this._stop()
    this._playing = false
    this._suspended = false
    this._setPauseUi(false)
    if (this.hasStatusTarget) this.statusTarget.setAttribute("aria-live", "polite")
    this._announce()
  }

  // Hover/focus pause — only auto-resume what autoplay started, never override an explicit pause.
  suspend() {
    if (this._playing) {
      this._stop()
      this._suspended = true
      if (this.hasStatusTarget) this.statusTarget.setAttribute("aria-live", "polite")
    }
  }
  resume(event) {
    if (!this._suspended || this._isAttended(event)) return

    this._suspended = false
    this.play()
  }

  // relatedTarget is what gets focus next. It is empty when another window took the focus,
  // and then the page keeps its active element.
  _isAttended({ type, relatedTarget } = {}) {
    if (type === "focusout") {
      return this.element.contains(relatedTarget ?? document.activeElement) || this.element.matches(":hover")
    }

    return this.element.contains(document.activeElement)
  }

  // The server doesn't know the slide or whether it is paused. A status emptied and
  // refilled would also be read out again.
  _keepSpokenState(event) {
    const { target, detail: { newElement } } = event
    const kept = (this.hasStatusTarget && target === this.statusTarget) ||
      (this.hasPauseTarget && target === this.pauseTarget)
    if (kept && newElement) event.preventDefault()
  }

  _redraw({ target }) {
    if (target !== this.element) return

    this._show(Math.max(0, Math.min(this._index, this._count - 1)))
    this._watchSlides()
    if (this.hasStatusTarget && this.statusTarget.textContent !== this._position) this._announce()
  }

  // Turbo's copy of the page, shown by the Back button, keeps what the visitor pressed.
  get _wasPaused() { return this.hasPauseTarget && this.pauseTarget.dataset.playing === "false" }

  get _count() { return this.trackTarget.children.length }

  get _position() { return `${this._index + 1} / ${this._count}` }

  _stop() {
    if (this._timer) clearInterval(this._timer)
    this._timer = null
  }

  _go(index) {
    if (this.loopValue) index = ((index % this._count) + this._count) % this._count
    else index = Math.max(0, Math.min(index, this._count - 1))
    this._show(index)
    this._announce()
  }

  _show(index) {
    this._index = this.indexValue = index
    this.trackTarget.style.transform = `translateX(-${index * 100}%)`
    this._updateDots()
    this._reachSlidesInView()
    this.element.scrollLeft = 0 // the browser may have scrolled it to show a link
  }

  // Watched again after a refresh, which brings new slides and drops `inert` from old ones.
  _watchSlides() {
    this._slidesInView.disconnect()
    Array.from(this.trackTarget.children).forEach((slide) => this._slidesInView.observe(slide))
  }

  // Worked out from where the move will end, so Tab can't land on a slide that is leaving.
  // Measured, because a host can show several slides at once, or not clip them.
  _reachSlidesInView() {
    const frame = this.trackTarget.getBoundingClientRect()
    if (frame.width === 0) return // hidden, and the observer calls again when it shows

    const clips = getComputedStyle(this.element).overflowX !== "visible"
    const start = frame.left + this._index * frame.width
    Array.from(this.trackTarget.children).forEach((slide) => {
      const { left, right, width } = slide.getBoundingClientRect()
      const showing = Math.min(right, start + frame.width) - Math.max(left, start)
      slide.inert = clips && showing < width * IN_VIEW
    })
  }

  _updateDots() {
    if (!this.hasDotsTarget) return
    Array.from(this.dotsTarget.children).forEach((dot, i) =>
      dot.setAttribute("aria-current", String(i === this._index)))
  }

  _announce() {
    if (this.hasStatusTarget) this.statusTarget.textContent = this._position
  }

  _setPauseUi(playing) {
    if (!this.hasPauseTarget) return
    const t = this.pauseTarget
    t.setAttribute("aria-label", playing ? t.dataset.labelPause : t.dataset.labelPlay)
    const path = t.querySelector("path")
    if (path) path.setAttribute("d", playing ? t.dataset.iconPause : t.dataset.iconPlay)
    t.dataset.playing = String(playing)
  }
}
