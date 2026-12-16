import { Controller } from "@hotwired/stimulus"

// Opens an embed's player where its stand-in was; without this the stand-in's link opens the player's own page.
// Sits outside the sanitized text, which keeps no data attributes. See /docs/developer/embeds.
export default class extends Controller {
  async open(event) {
    const link = event.target.closest("a.embed__open")
    if (!link || event.defaultPrevented || event.button !== 0 || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return
    if (link.origin !== location.origin || !link.pathname.startsWith("/embeds/")) return

    event.preventDefault()
    const player = await this.#player(link.href)
    if (!player) return location.assign(link.href)

    link.replaceWith(player)
    player.querySelector("iframe").focus()
  }

  // A page refresh would put the stand-in back over a player someone is using.
  keep(event) {
    if (event.target.matches(".embed") && event.target.querySelector("[data-embed-player]")) event.preventDefault()
  }

  async #player(address) {
    try {
      const response = await fetch(address, { headers: { Accept: "text/html" } })
      if (!response.ok) return null
      const page = new DOMParser().parseFromString(await response.text(), "text/html")
      const player = page.querySelector("[data-embed-player]")
      return player && document.importNode(player, true)
    } catch {
      return null
    }
  }
}
