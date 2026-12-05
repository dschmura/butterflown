import { Controller } from "@hotwired/stimulus"

// A refused form morphed into place keeps the boxes as they were clicked: the browser stops following the
// checked attribute once someone has clicked. This puts back what the server chose. See /docs/developer/tags.
export default class extends Controller {
  sync() {
    this.element.querySelectorAll("input[type=radio], input[type=checkbox]").forEach((input) => {
      input.checked = input.hasAttribute("checked")
    })
  }
}
