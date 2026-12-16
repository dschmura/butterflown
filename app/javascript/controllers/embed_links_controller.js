import { Controller } from "@hotwired/stimulus"

// Turns a provider's link pasted in the editor into an embed. Any other link, or a refusal, stays a link.
export default class extends Controller {
  static targets = ["status"]
  static values = { url: String, hosts: Array, made: String }

  async insert(event) {
    const { url, replaceLinkWith } = event.detail
    if (!this.#offered(url)) return

    const embed = await this.#embedFor(url)
    if (!embed) return

    replaceLinkWith(embed.html, { attachment: { sgid: embed.sgid, contentType: embed.content_type } })
    this.statusTarget.textContent = this.madeValue.replace("%{provider}", () => embed.provider)
  }

  #offered(address) {
    try {
      return this.hostsValue.includes(new URL(address).host)
    } catch {
      return false
    }
  }

  async #embedFor(address) {
    try {
      const response = await fetch(this.urlValue, {
        method: "POST",
        headers: { "Content-Type": "application/json", Accept: "application/json", "X-CSRF-Token": document.querySelector("meta[name='csrf-token']")?.content },
        body: JSON.stringify({ address })
      })
      return response.ok ? await response.json() : null
    } catch {
      return null
    }
  }
}
