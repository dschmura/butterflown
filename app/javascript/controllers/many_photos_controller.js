import { Controller } from "@hotwired/stimulus"

// Any number of photos added to a person's own: sent one after another, so none waits on the rest and one refused
// costs only itself. Without script the form sends up to ten together. See /docs/developer/memories.
export default class extends Controller {
  static targets = ["form", "status", "bar", "refused", "added", "notAdded", "reasons"]
  static values = { words: Object, maxBytes: Number, frame: String }

  connect() {
    const hint = this.input.getAttribute("aria-describedby")?.split(" ").map((id) => document.getElementById(id)).find(Boolean)
    if (hint) hint.textContent = this.wordsValue.hint
  }

  async send(event) {
    const chosen = [...this.input.files]
    if (chosen.length === 0 && !this.files) return

    event.preventDefault()
    this.formTarget.reset()
    // More chosen while some are being sent join the end of the line.
    if (this.files) {
      if (chosen.length === 0) return
      this.files.push(...chosen)
      return this.announce()
    }

    this.files = chosen
    this.announce()
    this.refusedTarget.hidden = true
    this.barTarget.hidden = false
    const result = await this.sendAll(this.files)
    this.files = null
    if (!this.element.isConnected) return

    this.barTarget.hidden = true
    this.show(result)
    if (result.added > 0) this.redrawPhotos()
  }

  async sendAll(files) {
    const result = { added: 0, reasons: [], left: 0 }
    for (const [index, file] of files.entries()) {
      if (!this.element.isConnected) break

      this.progress(index, files.length)
      const answer = file.size >= this.maxBytesValue ? { refusal: this.wordsValue.too_big } : await this.sendOne(file)
      if (answer.added) result.added += 1
      if (answer.refusal) result.reasons.push(this.fill("refused", { name: file.name, reason: answer.refusal }))
      if (!answer.stop) continue

      // Those after it weren't sent, nor was this one unless it was refused by name.
      result.left = files.length - index - (answer.refusal ? 1 : 0)
      if (answer.why) result.reasons.push(answer.why)
      break
    }
    return result
  }

  async sendOne(file) {
    const body = new FormData(this.formTarget)
    body.delete(this.input.name)
    body.append(this.input.name, file)
    try {
      const response = await fetch(this.formTarget.action, { method: "POST", body, headers: { Accept: "application/json" } })
      if (response.status === 201) return { added: true }
      if (response.status === 422) {
        const { refusal, full } = await response.json()
        return { refusal, stop: full }
      }
      if (response.status === 429) return { stop: true, why: (await response.json()).error }
    } catch {
      // Told below, with how many are left.
    }
    return { stop: true, why: this.wordsValue.dropped }
  }

  // ---------- showing ----------

  // Only how many there are; the bar tells the rest to whoever asks.
  announce() {
    this.statusTarget.textContent = this.counted("adding", this.files.length)
  }

  progress(index, total) {
    const bar = this.barTarget.querySelector("progress")
    bar.max = total
    bar.value = index
    this.barTarget.querySelector("p").textContent = this.fill("progress", { number: index + 1, total })
  }

  show({ added, reasons, left }) {
    const said = added > 0 ? this.counted("added", added) : ""
    const missing = reasons.length > 0 || left > 0
    this.statusTarget.textContent = missing ? "" : said
    if (!missing) return

    this.addedTarget.textContent = said
    this.notAddedTarget.textContent = this.wordsValue.not_added
    const lines = left > 0 ? [...reasons, this.counted("left", left)] : reasons
    this.reasonsTarget.replaceChildren(...lines.map((line) => Object.assign(document.createElement("li"), { className: "wrap-anywhere", textContent: line })))
    this.refusedTarget.hidden = false
    this.refusedTarget.focus()
  }

  redrawPhotos() {
    const frame = document.getElementById(this.frameValue)
    if (frame.src) frame.reload()
    else frame.src = this.formTarget.action
  }

  get input() {
    return this.formTarget.querySelector("input[type=file]")
  }

  counted(key, count) {
    return this.fill(`${key}_${count === 1 ? "one" : "other"}`, { count })
  }

  fill(key, values) {
    return this.wordsValue[key].replace(/%\{(\w+)\}/g, (_token, name) => values[name])
  }
}
