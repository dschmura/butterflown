import { Controller } from "@hotwired/stimulus"

// Says plainly why the editor did not add a file; see /docs/developer/stored-files.
export default class extends Controller {
  static targets = ["status", "message"]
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
    messages: Object
  }

  initialize() {
    this.batch = 0
    this.batchOf = new WeakMap()
  }

  disconnect() {
    clearTimeout(this.dropTimer)
    this.dropTimer = null
  }

  refuse(event) {
    const { file } = event.detail
    this.#joinDrop(file)
    const message = this.#refusal(file)
    if (!message) return

    event.preventDefault()
    this.#show(message, this.batchOf.get(file))
  }

  uploaded(event) {
    const { file, error } = event.detail
    const batch = this.batchOf.get(file) ?? this.batch
    if (error) this.#show(this.#format(this.messagesValue.upload_failed, { name: file.name }), batch)
    else this.#clearBefore(batch)
  }

  #joinDrop(file) {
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

  #show(text, batch) {
    this.#clearBefore(batch)
    const alert = this.messageTarget.content.firstElementChild.cloneNode(true)
    alert.removeAttribute("role") // The region around it announces; a second live region would say it twice.
    alert.removeAttribute("aria-live")
    alert.querySelector("[data-slot='alert-description']").textContent = text
    alert.dataset.batch = batch
    this.statusTarget.append(alert)
  }

  #clearBefore(batch) {
    this.statusTarget.querySelectorAll("[data-batch]").forEach((alert) => {
      if (Number(alert.dataset.batch) < batch) alert.remove()
    })
  }
}
