import { Controller } from "@hotwired/stimulus"

// Says on each closed row of a memory's form what it holds, so checking doesn't mean opening. Without script a row
// with something in it stands open instead. See /docs/developer/screens.
export default class extends Controller {
  static targets = ["row", "answer"]
  static values = { words: Object }

  connect() {
    this.setUp()
  }

  // Also after a refused save, when Turbo morphs back the rows the server opened. One with a mistake in it stays open.
  setUp() {
    this.rowTargets
      .filter((row) => "filled" in row.dataset && !("refused" in row.dataset) && !row.contains(document.activeElement))
      .forEach((row) => { row.open = false })
    this.show()
  }

  show() {
    this.rowTargets.forEach((row, index) => { this.answerTargets[index].textContent = this.#answer(row) })
  }

  #answer(row) {
    switch (row.dataset.memoryRow) {
      case "when": return this.#when(row)
      case "where": return this.#field(row, "place").value.trim()
      case "who": return this.#who(row)
      case "tags": return this.#tags(row)
      case "more": return this.#more(row)
    }
  }

  #when(row) {
    const precision = row.querySelector("input[name$='[precision]']:checked").value
    if (precision === "day") return this.#day(this.#field(row, "day").value)

    const year = this.#field(row, "year").value.trim()
    if (!year) return ""

    const part = precision === "year" ? null : this.#field(row, precision).selectedOptions[0]
    const around = row.querySelector("input[type=checkbox][name$='[around]']").checked
    const period = around && precision === "season" ? this.wordsValue.seasons_within[part.value] : part?.textContent
    const date = part?.value ? this.#fill("within", { period, year }) : year
    return around ? this.#fill("around", { date }) : date
  }

  #day(value) {
    if (!value) return ""

    return new Intl.DateTimeFormat(document.documentElement.lang || "en", { dateStyle: "long", timeZone: "UTC" }).format(new Date(value))
  }

  // Its fields are disabled while the memory is anonymous and names nobody.
  #who(row) {
    const wasThere = row.querySelector("input[type=checkbox][name$='[author_was_there]']")
    if (wasThere.disabled) return ""

    const names = [wasThere.checked && this.wordsValue.you, ...this.#ticked(row, "[who_ids][]"), ...this.#typed(row, "who_others")].filter(Boolean)
    return names.length > 0 ? names.join(", ") : this.wordsValue.not_you
  }

  #tags(row) {
    return [...this.#ticked(row, "[tag_marks]"), ...this.#typed(row, "tag_others")].join(", ")
  }

  #ticked(row, name) {
    return [...row.querySelectorAll(`input[type=checkbox][name*='${name}']:checked`)].map((box) => box.closest("label").textContent.trim())
  }

  #typed(row, name) {
    return this.#field(row, name).value.split(",").map((word) => word.trim()).filter(Boolean)
  }

  #more(row) {
    const [follows] = this.#field(row, "follows_memory_id").selectedOptions
    return [
      this.#field(row, "content_warning").value.trim() && this.wordsValue.warning,
      row.querySelector("input[name$='_rule]'][value=author]:checked") && this.wordsValue.replies,
      follows?.value && this.#fill("follows", { memory: follows.textContent })
    ].filter(Boolean).join(", ")
  }

  #field(row, name) {
    return row.querySelector(`[name$='[${name}]']`)
  }

  #fill(key, values) {
    return Object.entries(values).reduce((text, [name, value]) => text.replace(`%{${name}}`, () => value), this.wordsValue[key])
  }
}
