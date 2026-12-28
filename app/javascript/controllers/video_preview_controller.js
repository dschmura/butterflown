import { Controller } from "@hotwired/stimulus"

const PATIENCE = 10000
const STILL_AT = 1
const STILL_WIDTH = 320

// Draws the writer's own still, name and length on a video in the editor; see /docs/developer/files-in-documents.
export default class extends Controller {
  static values = { caption: String }

  connect() {
    this.videos = new Map()
    this.observer = new MutationObserver(() => this.#draw())
    this.observer.observe(this.element, { childList: true, subtree: true })
  }

  disconnect() {
    this.observer.disconnect()
  }

  async start({ target, detail: { file } }) {
    if (!file.type.startsWith("video/")) return

    const video = { name: file.name, measure: this.#size(file.size) }
    this.videos.set(target.dataset.lexicalNodeKey, video)
    const { seconds, still } = await this.#read(file)
    if (seconds) video.measure = this.#clock(seconds)
    video.still = still
    this.#draw()
  }

  // The editor swaps the uploading figure for a new one in the same place, and undo can bring back either.
  finish({ target }) {
    const video = this.videos.get(target.dataset.lexicalNodeKey)
    const place = this.#figures.indexOf(target)
    if (!video || place < 0) return

    setTimeout(() => {
      const figure = this.#figures[place]
      if (figure) this.videos.set(figure.dataset.lexicalNodeKey, video)
      this.#draw()
    })
  }

  get #figures() {
    return [...this.element.querySelectorAll("figure[data-lexical-node-key]")]
  }

  #draw() {
    this.#figures.forEach((figure) => {
      const video = this.videos.get(figure.dataset.lexicalNodeKey)
      if (!video) return

      const icon = figure.querySelector(".attachment__icon")
      if (icon && video.still) icon.replaceWith(this.#still(video))
      const caption = figure.querySelector(".attachment__caption--editable")
      if (caption) this.#name(figure, caption, video)
    })
  }

  #still({ still }) {
    const image = new Image()
    image.src = still
    image.alt = "" // The name beside it says which video it is.
    image.draggable = false
    image.dataset.videoStill = ""
    return image
  }

  // Each change here wakes the observer, so nothing is written twice.
  #name(figure, caption, { name, measure }) {
    let facts = figure.querySelector("[data-video-facts]")
    if (!facts) {
      facts = document.createElement("span")
      facts.dataset.videoFacts = ""
      facts.append(document.createElement("strong"), document.createElement("span"))
      facts.firstChild.textContent = name
      caption.before(facts)
    }
    if (facts.lastChild.textContent !== measure) facts.lastChild.textContent = measure

    const text = caption.querySelector(".attachment__caption-text")
    if (caption.hasAttribute("data-placeholder") && text.textContent !== this.captionValue) text.textContent = this.captionValue
  }

  // Whatever this browser can't read stays null, and the icon stays.
  #read(file) {
    return new Promise((resolve) => {
      const video = document.createElement("video")
      const address = URL.createObjectURL(file)
      const answer = (still = null) => {
        clearTimeout(timer)
        resolve({ still, seconds: Number.isFinite(video.duration) ? video.duration : null })
        video.removeAttribute("src")
        URL.revokeObjectURL(address)
      }
      const timer = setTimeout(answer, PATIENCE)
      video.muted = true
      video.playsInline = true
      video.preload = "auto"
      video.onloadeddata = () => { video.currentTime = Math.min(STILL_AT, (video.duration || 0) / 2) }
      video.onseeked = () => answer(this.#frame(video))
      video.onerror = () => answer()
      video.src = address
    })
  }

  #frame(video) {
    if (!video.videoWidth) return null

    const canvas = document.createElement("canvas")
    canvas.width = Math.min(STILL_WIDTH, video.videoWidth)
    canvas.height = Math.max(1, Math.round(canvas.width * video.videoHeight / video.videoWidth))
    canvas.getContext("2d").drawImage(video, 0, 0, canvas.width, canvas.height)
    return canvas.toDataURL("image/jpeg", 0.8)
  }

  // As StoredFile#recording_length writes it: "3:12", or "1:02:05" past an hour.
  #clock(length) {
    const seconds = Math.round(length)
    const pad = (value) => String(value).padStart(2, "0")
    const [hours, minutes] = [Math.floor(seconds / 3600), Math.floor(seconds / 60) % 60]
    return hours ? `${hours}:${pad(minutes)}:${pad(seconds % 60)}` : `${minutes}:${pad(seconds % 60)}`
  }

  #size(bytes) {
    const [value, unit] = bytes < 1024 * 1024 ? [bytes / 1024, "kilobyte"] : [bytes / (1024 * 1024), "megabyte"]
    return new Intl.NumberFormat(document.documentElement.lang || undefined, { style: "unit", unit, unitDisplay: "short", maximumSignificantDigits: 3 }).format(value)
  }
}
