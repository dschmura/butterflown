import { Controller } from "@hotwired/stimulus"
import { TypeAhead } from "keyboard/keyboard_nav"

// The WAI-ARIA tree view: one Tab stop, and keys that follow the shape of the tree.
export default class extends Controller {
  static targets = ["item", "group"]
  #stop = null
  #typed = new TypeAhead()
  #noted = null

  connect() {
    this.#closeNewGroups()
    this.#stop = this.itemTargets.find((item) => item.getAttribute("tabindex") === "0")
    this.#keepOneStop()
    this.#changes.observe(this.element, { childList: true, subtree: true })
    this.element.addEventListener("turbo:before-morph-element", this.#noteRows)
    this.element.addEventListener("turbo:morph-element", this.#restoreRows)
  }

  disconnect() {
    this.#changes.disconnect()
    this.element.removeEventListener("turbo:before-morph-element", this.#noteRows)
    this.element.removeEventListener("turbo:morph-element", this.#restoreRows)
    this.#typed.cancel()
  }

  // Tab comes back to the row that last had focus.
  remember({ target }) {
    if (!this.itemTargets.includes(target)) return

    this.#stop = target
    this.#keepOneStop()
  }

  // The arrow opens a link's items. The rest of the link still goes where it goes.
  press(event) {
    const item = event.target.closest("[data-tree-target~=item]")
    if (!item?.hasAttribute("aria-expanded")) return
    if (item.localName === "a" && !event.target.closest("[data-tree-target~=toggle]")) return

    event.preventDefault()
    this.#setOpen(item, !this.#isOpen(item))
  }

  move(event) {
    const { key, target: item } = event
    if (event.defaultPrevented || event.ctrlKey || event.altKey || event.metaKey) return
    if (!this.itemTargets.includes(item)) return

    const act = key === " " && this.#spaceFitsTyped ? null : this.#actions(item)[key]
    if (!act && key.length !== 1) return

    event.preventDefault()
    if (!act) return this.#goToTyped(key, item)

    this.#typed.cancel()
    act(event)
  }

  #actions(item) {
    const rows = this.#rows
    const place = rows.indexOf(item)
    const rightToLeft = getComputedStyle(this.element).direction === "rtl"
    const closed = item.getAttribute("aria-expanded") === "false"
    const goIn = () => closed ? this.#setOpen(item, true) : this.#groupOf(item)?.querySelector("[role=treeitem]")?.focus()
    const goOut = () => this.#isOpen(item) ? this.#setOpen(item, false) : this.#parentOf(item)?.focus()
    const press = ({ repeat }) => { if (!repeat) item.click() }

    return {
      ArrowDown: () => rows[place + 1]?.focus(),
      ArrowUp: () => rows[place - 1]?.focus(),
      ArrowRight: rightToLeft ? goOut : goIn,
      ArrowLeft: rightToLeft ? goIn : goOut,
      Home: () => rows[0].focus(),
      End: () => rows.at(-1).focus(),
      Enter: press,
      " ": press,
      "*": () => this.#openLevel(item)
    }
  }

  // "new" and a space can still be "New York". With no such row, Space presses the one they are on.
  get #spaceFitsTyped() {
    const start = `${this.#typed.buffer} `
    return start !== " " && this.#rows.some((row) => row.textContent.trim().toLowerCase().startsWith(start))
  }

  // From the second letter on, the row someone is already on may still be the one they mean.
  #goToTyped(letter, item) {
    const rows = this.#rows
    const from = rows.indexOf(item) - (this.#typed.push(letter).length > 1 ? 1 : 0)
    rows[this.#typed.match(rows, from)]?.focus()
  }

  // The server sends every list open, for a page without JavaScript, and marks the ones to close.
  #closeNewGroups() {
    this.groupTargets.filter((group) => group.dataset.start === "closed").forEach((group) => {
      this.#mark(group.previousElementSibling, false)
    })
  }

  // Rows can come and go with a refresh.
  #changes = new MutationObserver(() => {
    this.#closeNewGroups()
    this.#keepOneStop()
  })

  // The server doesn't know what someone opened, or where they are, so a refresh puts both back.
  #noteRows = ({ target, detail: { newElement } }) => {
    if (target !== this.element || !newElement) return

    const oldRows = this.#matchRows(this.element, newElement)
    const newIds = new Map([...oldRows].map(([row, old]) => [old, row.id]))
    const parents = [...newElement.querySelectorAll("[role=treeitem][aria-expanded]")]
    this.#noted = {
      open: new Map(parents.map((row) => [row.id, this.#shouldOpen(row, oldRows.get(row))])),
      stop: newIds.get(this.#stop),
      focused: newIds.get(document.activeElement)
    }
  }

  #restoreRows = ({ target }) => {
    if (target !== this.element || !this.#noted) return

    const { open, stop, focused } = this.#noted
    this.#noted = null
    const rows = new Map(this.itemTargets.map((row) => [row.id, row]))
    open.forEach((isOpen, id) => this.#mark(rows.get(id), isOpen))
    this.itemTargets.filter((row) => !this.#groupOf(row)).forEach((row) => row.removeAttribute("aria-expanded"))
    this.#stop = rows.get(stop)
    this.#keepOneStop()
    rows.get(focused)?.focus({ preventScroll: true })
  }

  #shouldOpen(row, old) {
    return old?.hasAttribute("aria-expanded") ? this.#isOpen(old) : this.#groupOf(row).dataset.start !== "closed"
  }

  // Finds the old row each new one stands for. A changed label also changes the id.
  #matchRows(oldList, newList, found = new Map()) {
    const [olds, news] = [oldList, newList].map((list) => [...list.children].map((entry) => entry.firstElementChild))
    const taken = new Set()
    const match = (row, old) => { found.set(row, old); taken.add(old) }

    // "Inbox (3)" and "Inbox (4)" are the same row.
    const withoutCount = (row) => row.textContent.replace(/\s*\([\d.,\s]+\)\s*$/, "")
    const waysToKnowIt = [(row) => row.id, (row) => row.textContent, withoutCount]
    waysToKnowIt.forEach((name) => {
      const byName = new Map(olds.filter((old) => !taken.has(old)).reverse().map((old) => [name(old), old]))
      news.filter((row) => !found.has(row)).forEach((row) => {
        const old = byName.get(name(row))
        if (old && byName.delete(name(row))) match(row, old)
      })
    })

    // Renamed rows are still between the same two.
    const run = (rows, from, known) => {
      const end = rows.findIndex((row, place) => place >= from && known.has(row))
      return rows.slice(from, end === -1 ? undefined : end)
    }
    news.forEach((row, place) => {
      if (found.has(row) || (place > 0 && !found.has(news[place - 1]))) return

      const renamed = run(news, place, found)
      const were = run(olds, olds.indexOf(found.get(news[place - 1])) + 1, taken)
      if (renamed.length === were.length) renamed.forEach((one, index) => match(one, were[index]))
    })

    news.forEach((row) => {
      const lists = [found.get(row), row].map((one) => one && this.#groupOf(one))
      if (lists[0] && lists[1]) this.#matchRows(...lists, found)
    })
    return found
  }

  #openLevel(item) {
    this.itemTargets
      .filter((other) => this.#parentOf(other) === this.#parentOf(item) && other.hasAttribute("aria-expanded"))
      .forEach((other) => this.#setOpen(other, true))
  }

  #setOpen(item, open) {
    const group = this.#groupOf(item)
    if (!open && group.contains(document.activeElement)) item.focus()
    if (!open && group.contains(this.#stop)) this.#stop = item
    this.#mark(item, open)
    this.#keepOneStop()
  }

  // What a row says and what its list shows always change together.
  #mark(item, open) {
    const group = this.#groupOf(item)
    delete group.dataset.start
    item.setAttribute("aria-expanded", String(open))
    group.hidden = !open
  }

  #isOpen(item) {
    return item.getAttribute("aria-expanded") === "true"
  }

  // A row's own items are the list right after it.
  #groupOf(item) {
    return item.nextElementSibling
  }

  #parentOf(item) {
    return item.closest("[role=group]")?.previousElementSibling
  }

  // The rows someone can reach now: none of the lists around them is closed.
  get #rows() {
    return this.itemTargets.filter((item) => !item.closest("[role=group][hidden]"))
  }

  #keepOneStop() {
    const rows = this.#rows
    if (!rows.includes(this.#stop)) this.#stop = rows.find((row) => row.ariaCurrent) ?? rows[0]
    this.itemTargets.forEach((row) => row.setAttribute("tabindex", row === this.#stop ? "0" : "-1"))
  }
}
