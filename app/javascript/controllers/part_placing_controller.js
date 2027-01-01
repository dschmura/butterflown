import { Controller } from "@hotwired/stimulus"

const MARKER = "application/vnd.butterflown.part"
// Lexical's own: the writing changes without taking the focus.
const QUIETLY = { tag: "skip-dom-selection" }
// No step of its own to undo: undoing it would put back what the form no longer has.
const IN_PASSING = { tag: ["skip-dom-selection", "history-merge"] }

// Puts a photo or file of a memory's form in its writing, where the cursor was, or takes it out again. The writing alone
// says what is placed; each button follows it. See /docs/developer/screens.
export default class extends Controller {
  static targets = ["chip", "status"]
  static values = { words: Object }

  connect() {
    this.follow()
  }

  toggle({ target }) {
    const button = target.closest("[data-place]")
    const placed = this.nodesOf(button)
    if (placed.length > 0) this.takeOut(placed)
    else this.putIn(button)
    this.statusTarget.textContent = placed.length > 0 ? this.wordsValue.taken : this.wordsValue.placed
    this.follow()
    button.focus()
  }

  // Pressed in the writing, it opens larger with its fields, as from its thumbnail. Beside it is still the writing.
  open({ target }) {
    const line = target.closest("[data-lexical-node-key]")
    const node = this.placed.find((placed) => placed.__key === line?.dataset.lexicalNodeKey)
    if (node && target === line) return this.standAfter(node)

    const photo = this.buttons.find((button) => button.dataset.place === node?.sgid)?.closest("fieldset")
    if (!photo) return

    this.opened = node
    this.dispatch("opened", { detail: { photo, goBack: () => this.standAfter(this.opened) } })
    photo.querySelector("[data-file-caption], [name$='[alt_text]']").focus()
  }

  // After it, not on it, where the next key would take it out. Taken out and put back meanwhile, it is found by its place.
  standAfter({ __key, sgid }) {
    this.editor.focus()
    this.editor.editor.update(() => {
      const node = this.placed.find((placed) => placed.__key === __key) ?? this.placed.find((placed) => placed.sgid === sgid)
      node?.selectNext()
    })
  }

  putIn(button) {
    const node = document.createElement("action-text-attachment")
    Object.entries({ sgid: button.dataset.place, "content-type": MARKER, content: this.draw(button) }).forEach(([name, value]) => node.setAttribute(name, value))
    const page = document.implementation.createHTMLDocument()
    page.body.append(node)
    this.editor.contents.insertDOM(page, QUIETLY)
  }

  takeOut(nodes, how = QUIETLY) {
    this.editor.editor.update(() => nodes.forEach((node) => node.remove()), how)
  }

  // With what it stood between, for a removal that is undone, and its turn there, should both of those go too.
  letGo(nodes) {
    this.places ??= new Map()
    this.editor.editor.read(() => nodes.forEach((node) => {
      this.places.set(node.sgid, { node, before: node.getPreviousSibling(), after: node.getNextSibling(), parent: node.getParent(), turn: node.getIndexWithinParent() })
    }))
    this.takeOut(nodes, IN_PASSING)
  }

  putBack(button) {
    const { node: { contentType, constructor }, before, after, parent, turn } = this.places.get(button.dataset.place)
    this.places.delete(button.dataset.place)
    this.editor.editor.update(() => {
      const node = new constructor({ sgid: button.dataset.place, contentType, innerHtml: this.draw(button) })
      if (before?.isAttached()) before.getLatest().insertAfter(node)
      else if (after?.isAttached()) after.getLatest().insertBefore(node)
      else if (parent.isAttached()) parent.getLatest().splice(Math.min(turn, parent.getLatest().getChildrenSize()), 0, [node])
    }, IN_PASSING)
  }

  // What was taken off the form goes from the writing too, but for a photo until its replacement is there.
  follow() {
    if (this.element.querySelector("[data-replacing]")) return

    const buttons = this.buttons
    const here = buttons.map((button) => button.dataset.place)
    const gone = this.placed.filter((node) => !here.includes(node.sgid))
    if (gone.length > 0) this.letGo(gone)
    const back = [...this.places?.keys() ?? []].map((place) => buttons.find((button) => button.dataset.place === place)).filter(Boolean)
    back.forEach((button) => this.putBack(button))

    buttons.forEach((button) => {
      const nodes = this.nodesOf(button)
      const words = nodes.length > 0 ? this.wordsValue.take : this.wordsValue.put
      if (button.textContent !== words) button.textContent = words
      button.hidden = false
      button.toggleAttribute("data-placed", nodes.length > 0)
      nodes.filter((node) => node.innerHtml === "…").forEach((node) => this.redraw(node, button))
    })
  }

  // The new photo's picture may still be on its way: it is drawn by its name until then.
  swap({ detail: { photo, added } }) {
    const button = added.querySelector("[data-place]")
    this.nodesOf(photo.querySelector("[data-place]")).forEach((node) => this.redraw(node, button, { ...QUIETLY, discrete: true }))
    const picture = added.querySelector("[data-photo-side] img")
    if (!picture?.complete) picture?.addEventListener("load", () => this.nodesOf(button).forEach((node) => this.redraw(node, button)), { once: true })
  }

  // Its caption or description is its name in the writing.
  renamed({ target }) {
    const button = target.matches("[data-file-caption], [name$='[alt_text]']") && target.closest("fieldset")?.querySelector("[data-place]")
    if (button) this.nodesOf(button).forEach((node) => this.redraw(node, button))
  }

  redraw({ contentType, constructor, __key }, button, how = QUIETLY) {
    const [sgid, innerHtml] = [button.dataset.place, this.draw(button)]
    this.editor.editor.update(() => {
      const drawn = this.placed.find((node) => node.__key === __key)?.replace(new constructor({ sgid, contentType, innerHtml }))
      if (drawn && this.opened?.__key === __key) this.opened = drawn
    }, how)
  }

  draw(button) {
    const block = button.closest("fieldset")
    const chip = this.chipTarget.content.firstElementChild.cloneNode(true)
    const [picture, name] = [chip.querySelector("img"), chip.querySelector("[data-chip-name]")]
    const shown = this.pictureOf(block)
    if (shown) picture.src = shown
    else picture.remove()
    name.textContent = this.nameOf(block)
    return chip.outerHTML
  }

  nameOf(block) {
    const said = block.querySelector("[data-file-caption], [name$='[alt_text]']")?.value.trim()
    return said || block.querySelector("[data-file-name], [data-photo-name]")?.textContent.trim() || block.querySelector("legend").textContent.trim()
  }

  // The writing takes no address of a file still in the browser, so it is given a small copy.
  pictureOf(block) {
    const shown = block.querySelector("[data-photo-side] img, [data-file-picture] video:not([hidden])")
    const [width, height] = [shown?.naturalWidth || shown?.videoWidth, shown?.naturalHeight || shown?.videoHeight]
    if (!width) return null
    if (!shown.src.startsWith("blob:")) return shown.getAttribute("src")

    const scale = Math.min(1, 480 / width)
    const copy = Object.assign(document.createElement("canvas"), { width: width * scale, height: height * scale })
    copy.getContext("2d").drawImage(shown, 0, 0, copy.width, copy.height)
    return copy.toDataURL("image/jpeg", 0.7)
  }

  nodesOf(button) {
    return this.placed.filter((node) => node.sgid === button.dataset.place)
  }

  get placed() {
    const state = this.editor?.editor?.getEditorState()
    return state ? state.read(() => [...state._nodeMap.values()].filter((node) => node.contentType === MARKER && node.isAttached())) : []
  }

  // Those of photos and files staying on the form.
  get buttons() {
    return [...this.element.querySelectorAll("[data-place]")].filter((button) => {
      const block = button.closest("fieldset")
      return !("removed" in block.dataset) && !block.querySelector("[type=checkbox][name$='[_destroy]']")?.checked
    })
  }

  get editor() {
    return this.element.querySelector("lexxy-editor[data-memory-words]")
  }
}
