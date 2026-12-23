import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["body", "search", "pageLabel", "sortIndicator", "status"]
  static values = {
    perPage: { type: Number, default: 10 },
    total:   { type: Number, default: 0 }
  }

  connect() {
    this.#allRows = this.#rowsInPage()
    this.#filtered = [...this.#allRows]
    this.#page = 1
    this.#sorts = []
    this.#render()

    this.element.addEventListener("turbo:before-morph-element", this.#prepareForMorph)
    this.element.addEventListener("turbo:before-morph-attribute", this.#keepTypedText)
    this.element.addEventListener("turbo:morph-element", this.#redraw)
  }

  disconnect() {
    this.element.removeEventListener("turbo:before-morph-element", this.#prepareForMorph)
    this.element.removeEventListener("turbo:before-morph-attribute", this.#keepTypedText)
    this.element.removeEventListener("turbo:morph-element", this.#redraw)
  }

  filter() {
    this.#applyFilter()
    this.#page = 1
    this.#sorts = []
    this.#clearSortIndicators()
    this.#clearAriaSort()
    this.#render()
  }

  sort({ params: { key } }) {
    const last = this.#sorts.at(-1)
    if (last?.key !== key) {
      this.#sorts = [...this.#sorts.filter(sort => sort.key !== key), { key, dir: "asc" }]
    } else if (last.dir === "asc") {
      last.dir = "desc"
    } else {
      this.#sorts = []
    }

    this.#showSort()
    this.#applyFilter() // from the server's order, so clearing the sort restores it
    this.#applySort()
    this.#page = 1
    this.#render()
  }

  prevPage() {
    if (this.#page > 1) { this.#page--; this.#render() }
  }

  nextPage() {
    if (this.#page < this.#totalPages) { this.#page++; this.#render() }
  }

  // Rows carry no id, so a morph matches them by position: back in the server's order,
  // each one meets itself, and focus inside it stays with it.
  #prepareForMorph = (event) => {
    if (!event.detail.newElement) return // removed, not morphed

    if (event.target === this.element) this.#arrange(this.#allRows)
    // The server sends the count empty. Clearing and refilling it would read it out again.
    if (this.hasStatusTarget && event.target === this.statusTarget) event.preventDefault()
  }

  #keepTypedText = (event) => {
    if (this.hasSearchTarget && event.target === this.searchTarget && event.detail.attributeName === "value") {
      event.preventDefault()
    }
  }

  #redraw = ({ target }) => {
    if (target !== this.element) return

    this.#allRows = this.#rowsInPage()
    const sortable = this.#sortableHeaders().map(th => this.#keyOf(th))
    if (!sortable.includes(this.#sorts.at(-1)?.key)) this.#sorts = []
    this.#applyFilter()
    this.#applySort()
    this.#showSort()
    this.#page = Math.min(this.#page, this.#totalPages)
    this.#render()
  }

  #rowsInPage() {
    return Array.from(this.bodyTarget.querySelectorAll("tr[data-data-table-row]"))
  }

  #applyFilter() {
    const q = this.hasSearchTarget ? this.searchTarget.value.trim().toLowerCase() : ""
    this.#filtered = q
      ? this.#allRows.filter(row =>
          row.textContent.toLowerCase().includes(q)
        )
      : [...this.#allRows]
  }

  #showSort() {
    this.#clearSortIndicators()
    const { key, dir } = this.#sorts.at(-1) ?? {}
    const indicator = this.sortIndicatorTargets.find(
      el => el.dataset.dataTableSortKey === key && el.dataset.dataTableDir === dir
    )
    if (key && indicator) indicator.dataset.active = dir

    // Reflect the active sort to assistive tech: the owning th gets
    // aria-sort=ascending|descending, every other sortable th resets to none.
    this.#updateAriaSort()
  }

  // Oldest first: each sort is stable, so an earlier one still orders the later one's ties.
  #applySort() {
    this.#sorts.forEach(({ key, dir }) => {
      const colIdx = this.#columnIndex(key)
      this.#filtered.sort((a, b) => {
        const av = a.cells[colIdx]?.textContent.trim() ?? ""
        const bv = b.cells[colIdx]?.textContent.trim() ?? ""
        const n = parseFloat(av) - parseFloat(bv)
        const cmp = isNaN(n) ? av.localeCompare(bv) : n
        return dir === "asc" ? cmp : -cmp
      })
    })
  }

  // Moving a row blurs what is focused inside it, so focus is put back.
  #arrange(rows) {
    const inPlace = this.#rowsInPage().slice(-rows.length)
    if (rows.every((row, i) => row === inPlace[i])) return

    const focused = document.activeElement
    rows.forEach(row => this.bodyTarget.appendChild(row))
    if (focused !== document.activeElement && this.element.contains(focused)) focused.focus({ preventScroll: true })
  }

  #render() {
    const rows = this.#filtered
    const perPage = this.perPageValue
    const total = rows.length

    const start = perPage > 0 ? (this.#page - 1) * perPage : 0
    const end   = perPage > 0 ? start + perPage : total

    // The DOM order has to match the sort, or aria-sort announces an order the rows don't have.
    // Before hiding anything: a hidden row can't take its focus back.
    this.#arrange(rows)
    this.#allRows.forEach(row => { row.style.display = "none" })
    rows.slice(start, end).forEach(row => { row.style.display = "" })

    if (this.hasPageLabelTarget) {
      this.pageLabelTarget.textContent =
        perPage > 0 && total > 0
          ? this.#interpolate(this.#pageTemplate, {
              page: this.#page, pages: this.#totalPages, rows: total
            })
          : this.#interpolate(this.#resultsTemplate, { count: total })
    }

    // Announce the result count to screen readers (filter/sort/page outcome).
    if (this.hasStatusTarget) {
      const count = this.#interpolate(this.#resultsTemplate, { count: total })
      if (this.statusTarget.textContent !== count) this.statusTarget.textContent = count
    }
  }

  #clearSortIndicators() {
    this.sortIndicatorTargets.forEach(el => delete el.dataset.active)
  }

  #updateAriaSort() {
    const active = this.#sorts.at(-1)
    this.#sortableHeaders().forEach(th => {
      const sorted = active && this.#keyOf(th) === active.key
      th.setAttribute("aria-sort", sorted ? (active.dir === "asc" ? "ascending" : "descending") : "none")
    })
  }

  #clearAriaSort() {
    this.#sortableHeaders().forEach(th => th.setAttribute("aria-sort", "none"))
  }

  #sortableHeaders() {
    return Array.from(this.element.querySelectorAll("th[aria-sort]"))
  }

  // Index among ALL header cells (not just sortable ones) so the cell offset
  // is correct even when non-sortable columns precede the sorted one.
  #columnIndex(key) {
    const headers = Array.from(this.element.querySelectorAll("thead th"))
    return headers.findIndex(th => this.#keyOf(th) === key)
  }

  #keyOf(th) {
    return th.querySelector("[data-data-table-key-param]")?.dataset.dataTableKeyParam
  }

  // Plain %{name} substitution matching the I18n template strings passed from
  // the component (data-data-table-*-template attributes on the root).
  #interpolate(template, vars) {
    return (template || "").replace(/%\{(\w+)\}/g, (_, name) =>
      name in vars ? vars[name] : `%{${name}}`
    )
  }

  get #resultsTemplate() {
    return this.element.dataset.dataTableResultsTemplate ?? ""
  }

  get #pageTemplate() {
    return this.element.dataset.dataTablePageTemplate ?? ""
  }

  get #totalPages() {
    return this.perPageValue > 0
      ? Math.max(1, Math.ceil(this.#filtered.length / this.perPageValue))
      : 1
  }

  #allRows = []
  #filtered = []
  #page = 1
  #sorts = []
}
