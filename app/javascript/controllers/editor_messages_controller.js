import { Controller } from "@hotwired/stimulus"

const PATIENCE = 5000

// In seconds, or null when this browser can't read the video: the server measures every one again.
function lengthOf(file) {
  return new Promise((resolve) => {
    const video = document.createElement("video")
    const address = URL.createObjectURL(file)
    const answer = () => {
      clearTimeout(timer)
      URL.revokeObjectURL(address)
      resolve(Number.isFinite(video.duration) && video.duration > 0 ? video.duration : null)
    }
    const timer = setTimeout(answer, PATIENCE)
    video.preload = "metadata"
    video.onloadedmetadata = answer
    video.onerror = answer
    video.src = address
  })
}

// Says plainly why the editor did not add a file; see /docs/developer/stored-files.
export default class extends Controller {
  static targets = ["status", "message", "ask"]
  static values = {
    types: Array,
    imageLimit: Number,
    pdfLimit: Number,
    svgLimit: Number,
    audioLimit: Number,
    videoLimit: Number,
    imageLimitLabel: String,
    pdfLimitLabel: String,
    svgLimitLabel: String,
    audioLimitLabel: String,
    videoLimitLabel: String,
    videoSeconds: Number,
    askUrl: String,
    longestSeconds: Number,
    longestSize: Number,
    messages: Object
  }

  initialize() {
    this.batch = 0
    this.batchOf = new WeakMap()
    this.measured = new WeakSet()
  }

  disconnect() {
    clearTimeout(this.dropTimer)
    this.dropTimer = null
  }

  refuse(event) {
    const { file } = event.detail
    this.#joinDrop(file)
    const message = this.#refusal(file)
    const video = this.typesValue.includes(file.type) && this.#fileType(file) === "video" && this.videoSecondsValue > 0
    if (!message && (!video || this.measured.has(file))) return

    event.preventDefault()
    if (!video) return this.#show(message, this.batchOf.get(file))

    const reading = this.#measure(file, message, event.target)
    if (!message) event.detail.reading = reading
  }

  // The editor asks for an answer at once and a length takes a moment, so a video that may come in is handed back to it.
  // `reading` in the event's detail settles once it has been, or has been refused.
  async #measure(file, tooLarge, editor) {
    const seconds = await lengthOf(file)
    if (!this.element.isConnected) return

    const batch = this.batchOf.get(file)
    if (tooLarge) return this.#show(tooLarge, batch, this.#askAddress(file, seconds))
    if (seconds > this.videoSecondsValue) return this.#show(this.#tooLong(file, seconds), batch, this.#askAddress(file, seconds))

    this.measured.add(file)
    editor.contents.uploadFiles([file], { selectLast: true })
  }

  #tooLong(file, seconds) {
    return this.#format(this.messagesValue.too_long_video, { name: file.name, length: this.#minutes(seconds), limit: this.#minutes(this.videoSecondsValue) })
  }

  // Rounded up, so a video just over never reads as the limit.
  #minutes(seconds) {
    return new Intl.NumberFormat(document.documentElement.lang || undefined, { style: "unit", unit: "minute", unitDisplay: "long" })
      .format(Math.ceil(seconds / 60))
  }

  // Only for one the site admins could say yes to; a length no browser could read is left for them to judge.
  #askAddress(file, seconds) {
    if (!this.askUrlValue || file.size > this.longestSizeValue || seconds > this.longestSecondsValue) return null

    const facts = new URLSearchParams({ bytes: file.size })
    if (seconds) facts.set("seconds", Math.ceil(seconds))
    return `${this.askUrlValue}?${facts}`
  }

  uploaded(event) {
    const { file, error } = event.detail
    const batch = this.batchOf.get(file) ?? this.batch
    if (error) this.#show(this.#format(this.#failure(error, file), { name: file.name }), batch)
    else this.#clearBefore(batch)
  }

  // Active Storage passes on the server's status, never its words.
  #failure(error, file) {
    const { storage_full, upload_failed, too_many_files, audios_waiting, videos_waiting } = this.messagesValue
    if (/^Error creating .*Status: 409$/.test(error)) return file.type.startsWith("audio/") ? audios_waiting : videos_waiting

    return { 429: too_many_files, 507: storage_full }[error.match(/Status: (\d+)$/)?.[1]] ?? upload_failed
  }

  // A video handed back once it is measured still belongs with what it came with.
  #joinDrop(file) {
    if (this.batchOf.has(file)) return

    if (!this.dropTimer) {
      this.batch += 1
      this.dropTimer = setTimeout(() => { this.dropTimer = null })
    }
    this.batchOf.set(file, this.batch)
  }

  #refusal(file) {
    if (!this.typesValue.includes(file.type)) {
      return this.#format(this.messagesValue.type_not_allowed, { name: file.name })
    }

    const fileType = this.#fileType(file)
    const { limit, label, message } = this.#limits[fileType]
    if (file.size <= limit) return null

    return this.#format(message, { name: file.name, size: this.#megabytes(file.size, limit), limit: label })
  }

  #fileType(file) {
    if (file.type === "application/pdf") return "pdf"
    if (file.type.startsWith("audio/")) return "audio"
    if (file.type.startsWith("video/")) return "video"
    const svgHeld = this.hasSvgLimitValue && this.svgLimitValue > 0 && this.svgLimitLabelValue
    return file.type === "image/svg+xml" && svgHeld ? "svg" : "image"
  }

  get #limits() {
    return {
      pdf: { limit: this.pdfLimitValue, label: this.pdfLimitLabelValue, message: this.messagesValue.too_large_pdf },
      svg: { limit: this.svgLimitValue, label: this.svgLimitLabelValue, message: this.messagesValue.too_large_svg },
      audio: { limit: this.audioLimitValue, label: this.audioLimitLabelValue, message: this.messagesValue.too_large_audio },
      video: { limit: this.videoLimitValue, label: this.videoLimitLabelValue, message: this.messagesValue.too_large_video },
      image: { limit: this.imageLimitValue, label: this.imageLimitLabelValue, message: this.messagesValue.too_large_image }
    }
  }

  // Three significant digits, as number_to_human_size writes them, and more only while a file just over would read as the limit.
  #megabytes(bytes, limit) {
    const format = (value, digits) => new Intl.NumberFormat(document.documentElement.lang || undefined, {
      style: "unit", unit: "megabyte", unitDisplay: "short", maximumSignificantDigits: digits
    }).format(value / (1024 * 1024))

    for (let digits = 3; digits < 9; digits++) {
      if (format(bytes, digits) !== format(limit, digits)) return format(bytes, digits)
    }
    return format(bytes, 9)
  }

  #format(template, values) {
    return template.replace(/%\{(\w+)\}/g, (_, key) => values[key])
  }

  #show(text, batch, askAddress = null) {
    this.#clearBefore(batch)
    const alert = this.messageTarget.content.firstElementChild.cloneNode(true)
    alert.removeAttribute("role") // The region around it announces; a second live region would say it twice.
    alert.removeAttribute("aria-live")
    alert.querySelector("[data-slot='alert-description']").textContent = text
    if (askAddress && this.hasAskTarget) {
      const link = this.askTarget.content.firstElementChild.cloneNode(true)
      link.href = askAddress
      alert.querySelector("[data-slot='alert-description']").append(link)
    }
    // A reason that comes late lasts until something is added after it was shown.
    alert.dataset.batch = this.batch
    this.statusTarget.append(alert)
  }

  #clearBefore(batch) {
    this.statusTarget.querySelectorAll("[data-batch]").forEach((alert) => {
      if (Number(alert.dataset.batch) < batch) alert.remove()
    })
  }
}
