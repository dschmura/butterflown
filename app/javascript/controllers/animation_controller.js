import { Controller } from "@hotwired/stimulus"

// Plays an animated image in place of its still, and stops it; without this the link opens the animation on its own.
// Sits outside the sanitized text, which keeps no data attributes. See /docs/developer/stored-files.
export default class extends Controller {
  static values = { stop: String }

  #playing = new Map()

  play(event) {
    const link = event.target.closest("a.animation__play")
    if (!link || event.defaultPrevented || event.button !== 0 || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return
    const image = link.closest("figure")?.querySelector("img")
    if (!image || link.origin !== location.origin) return

    event.preventDefault()
    const button = this.#stopButton(link)
    const still = { src: image.getAttribute("src"), srcset: image.getAttribute("srcset") }
    const stop = () => this.#stop(button)
    this.#playing.set(button, { image, link, still, stop })
    button.addEventListener("click", stop)
    image.addEventListener("error", stop)

    image.removeAttribute("srcset")
    image.src = link.href
    link.replaceWith(button)
    button.focus()
  }

  // A page refresh would put the link back over the button someone is using.
  keep(event) {
    if ([ ...this.#playing.keys() ].some((button) => event.target.matches("figure") && event.target.contains(button))) event.preventDefault()
  }

  // So a page kept for the back button never plays by itself.
  stopAll() {
    for (const button of [ ...this.#playing.keys() ]) this.#stop(button)
  }

  disconnect() {
    this.stopAll()
  }

  #stop(button) {
    const { image, link, still, stop } = this.#playing.get(button)
    this.#playing.delete(button)
    image.removeEventListener("error", stop)
    image.src = still.src
    if (still.srcset) image.srcset = still.srcset

    const focused = document.activeElement === button
    button.replaceWith(link)
    if (focused) link.focus()
  }

  #stopButton(link) {
    const button = document.createElement("button")
    button.type = "button"
    button.className = link.className
    button.append(...link.cloneNode(true).childNodes)
    button.querySelector(".animation__action").textContent = this.stopValue
    return button
  }
}
