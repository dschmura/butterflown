import { Controller } from "@hotwired/stimulus"

const initials = (name) => {
  const words = name.replace(/ \(.*/, "").split(/\s+/).filter(Boolean)
  return [words.at(0), words.length > 1 && words.at(-1)].filter(Boolean).map((word) => [...word][0].toUpperCase()).join("")
}

// Shows on a memory's form what was chosen in its dialogs, and opens the one a mistake is in. Without script the
// dialogs' fields stand on the form instead. See /docs/developer/screens.
export default class extends Controller {
  static targets = ["row", "answer", "chip"]
  static values = { words: Object, author: String }

  connect() {
    this.show()
  }

  // The form behind an open dialog changes once that closes, not while someone is still choosing.
  changed() {
    if (!this.element.querySelector("dialog[open]")) this.show()
  }

  // Also after a refused save, when Turbo morphs back rows the server left empty.
  show() {
    this.rowTargets.forEach((row, index) => {
      const answers = this.#answers(row)
      this.answerTargets[index].replaceChildren(...answers.map((words) => this.#chip(this.chipTargets[index], words)))
      row.toggleAttribute("data-answered", answers.length > 0)
      row.toggleAttribute("data-added", answers.length > this.#standing(row))
    })
  }

  // The error summary links to fields, and one in a closed dialog can't take the focus.
  follow(event) {
    const link = event.target.closest("a[href^='#']")
    const field = link && document.getElementById(link.hash.slice(1))
    const dialog = field?.closest("dialog:not([open])")
    if (!dialog || !this.element.contains(dialog)) return

    event.preventDefault()
    this.#modal(dialog).open()
    field.focus()
  }

  // Enter in a dialog's field is done with the dialog, not with the memory.
  done(event) {
    const dialog = event.target.closest("dialog[open]")
    if (!dialog || event.defaultPrevented || event.isComposing || !event.target.matches("input")) return

    event.preventDefault()
    this.#modal(dialog)?.close()
  }

  #modal(dialog) {
    return this.application.getControllerForElementAndIdentifier(dialog.closest("[data-controller~='modal']"), "modal")
  }

  // The author stands among who was there before anyone is added.
  #standing(row) {
    return row.dataset.memoryRow === "who" ? 1 : 0
  }

  #answers(row) {
    switch (row.dataset.memoryRow) {
      case "who": return this.#who(row)
      case "tags": return [...this.#ticked(row, "[tag_marks]"), ...this.#typed(row, "tag_others")]
      case "more": return this.#more(row)
    }
  }

  // Its fields are disabled while the memory is anonymous and names nobody.
  #who(row) {
    const wasThere = row.querySelector("input[type=checkbox][name$='[author_was_there]']")
    if (wasThere.disabled) return []

    return [wasThere.checked ? this.wordsValue.you : this.wordsValue.not_you, ...this.#ticked(row, "[who_ids][]"), ...this.#typed(row, "who_others")]
  }

  #more(row) {
    const [follows] = this.#field(row, "follows_memory_id").selectedOptions
    return [
      this.#field(row, "content_warning").value.trim() && this.wordsValue.warning,
      row.querySelector("input[name$='_rule]'][value=author]:checked") && this.wordsValue.replies,
      follows?.value && this.wordsValue.follows.replace("%{memory}", () => follows.textContent)
    ].filter(Boolean)
  }

  #chip(template, words) {
    const chip = template.content.firstElementChild.cloneNode(true)
    chip.querySelector("[data-words]").textContent = words
    const avatar = chip.querySelector("[data-initials]")
    if (avatar) avatar.textContent = initials(words === this.wordsValue.you || words === this.wordsValue.not_you ? this.authorValue : words)
    return chip
  }

  #ticked(row, name) {
    return [...row.querySelectorAll(`input[type=checkbox][name*='${name}']:checked`)].map((box) => box.closest("label").textContent.trim())
  }

  #typed(row, name) {
    return this.#field(row, name).value.split(",").map((word) => word.trim()).filter(Boolean)
  }

  #field(row, name) {
    return row.querySelector(`[name$='[${name}]']`)
  }
}
