import { Controller } from "@hotwired/stimulus"

// What Trix leaves out of a toolbar: buttons that work from the keyboard and say whether they are on.
export default class extends Controller {
  static targets = ["button", "address", "addressError"]
  static values = { addressError: String }

  showPressed({ attributes }) {
    this.buttonTargets.forEach((button) => {
      button.setAttribute("aria-pressed", Boolean(attributes[button.dataset.trixAttribute]))
    })
  }

  // Trix listens for the mouse button going down. A press from the keyboard is a click with no count.
  press(event) {
    if (event.detail > 0) return

    event.currentTarget.dispatchEvent(new MouseEvent("mousedown", { bubbles: true, cancelable: true }))
  }

  // There is nowhere to upload it, and Trix would show it as if there were.
  refuseFile(event) {
    event.preventDefault()
  }

  // The server sends the editor empty, so a refresh would take away what is being written.
  keepText(event) {
    if (event.detail.newElement && event.target.matches("trix-editor, trix-toolbar, input[type=hidden]")) event.preventDefault()
  }

  // Trix marks an address it refuses with a class alone. This runs after its own listeners.
  checkAddress() {
    if (!this.hasAddressTarget) return

    const refused = this.addressTarget.classList.contains("trix-validate")
    if (refused) this.addressTarget.setAttribute("aria-invalid", "true")
    else this.addressTarget.removeAttribute("aria-invalid")

    const message = refused ? this.addressErrorValue : ""
    if (this.addressErrorTarget.textContent !== message) this.addressErrorTarget.textContent = message
  }
}
