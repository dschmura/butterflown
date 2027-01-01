import { Controller } from "@hotwired/stimulus"

// How long an answer may take to finish arriving before we say it couldn't load.
const PATIENCE = 10000

// On a form, or a field outside one, that holds something someone hasn't saved. In the page, so
// that it goes when the form does, and comes back with it on the Back button.
const UNSAVED = "data-deferred-unsaved"

const holdsPlaceholder = ({ childNodes }) =>
  [...childNodes].some(({ nodeType, data }) => nodeType === Node.COMMENT_NODE && data === "deferred-placeholder")

// Says that a Turbo Frame is loading, the first time it does, and what to know when it can't.
export default class extends Controller {
  static targets = ["frame", "status", "message", "retry"]
  static values = { src: String, loading: String, failed: String, unsure: String }

  #loaded = false
  #address = null
  #arriving = false
  #served = null
  #touched = false
  #sentBack = null
  #saving = null
  #shown = false
  #askedBy = null
  #sentBackToPage = false

  // Turbo may have started, finished or given up before this controller was here to see it.
  connect() {
    this.element.addEventListener("turbo:before-morph-element", this.#keepWhatIsThere)
    this.#served = this.srcValue
    const frame = this.frameTarget
    const gaveUp = frame.querySelector(":scope > .turbo-frame-error")
    const answered = frame.hasAttribute("complete")
    const gotNothing = gaveUp || (answered && holdsPlaceholder(frame))
    // Turbo empties a frame for an answer that is this page. A part may also have nothing to show,
    // so ask again, now that this controller can tell which it is.
    const unclear = answered && !frame.hasChildNodes()
    this.#loaded = (answered || frame.getAttribute("refresh") === "morph") && !gotNothing && !unclear
    if (gotNothing) {
      gaveUp?.remove()
      this.#gotNothing()
    } else if (this.#loaded) {
      this.loaded({ target: frame })
    } else {
      // The page may be back from Turbo's cache, where a part that had failed loads by itself.
      frame.hidden = false
      this.retryTarget.hidden = true
      this.#say(this.messageTarget, "")
      this.#say(this.statusTarget, "")
      this.#catchUp()
    }
  }

  disconnect() {
    this.element.removeEventListener("turbo:before-morph-element", this.#keepWhatIsThere)
  }

  // "busy" goes as soon as an answer begins to arrive. `loaded` stays open until it is shown, or for
  // good if it was cut off. Asking again before that would stop an answer that is on its way.
  async #catchUp() {
    const frame = this.frameTarget
    const { loaded } = frame
    if (frame.hasAttribute("busy")) return this.#say(this.statusTarget, this.loadingValue)
    if (!await Promise.race([loaded, true])) return this.#askAgain()

    this.#say(this.statusTarget, this.loadingValue)
    await Promise.race([loaded, new Promise((resolve) => setTimeout(resolve, PATIENCE))])
    if (!this.#loaded && frame.loaded === loaded && !frame.hasAttribute("busy")) this.#fail()
  }

  // A redirect rewrites the frame's src, so the address first asked for is kept to try again.
  started({ target, detail: { url } }) {
    if (target !== this.frameTarget) return

    this.#address = url.href
    this.#arriving = false
    this.#saving = null
    const again = this.#askedByThePage
    this.#askedBy = this.#leftAlone || (this.#loaded && !again) ? "person" : "page"
    if (!again) this.#say(this.messageTarget, "")
    if (!this.#loaded) this.#say(this.statusTarget, this.loadingValue)
  }

  loaded({ target, type }) {
    if (target !== this.frameTarget) return
    // Turbo may have drawn this answer before the controller was here to see it.
    if (this.#sentBackToPage || holdsPlaceholder(target)) {
      this.#sentBackToPage = false
      return this.#gotNothing()
    }
    if (type && !this.#shown && !target.hasChildNodes()) return this.#askAgain()

    this.#loaded = true
    // A page refresh reloads a "morph" frame instead of emptying it. An eager one still follows
    // its links when Turbo brings it back from its cache.
    if (!this.#leftAlone) this.frameTarget.setAttribute("refresh", "morph")
    this.frameTarget.loading = "eager"
    this.frameTarget.hidden = false
    this.#say(this.statusTarget, "")
    this.#say(this.messageTarget, "")
    if (this.retryTarget === document.activeElement) this.#focusFrame()
    this.retryTarget.hidden = true
  }

  // What someone typed is worth more than what is new, so refreshes stop until it is saved.
  leaveAlone({ target, type, isTrusted }) {
    if (!this.frameTarget.contains(target) || !(this.#loaded || this.#shown)) return
    // Some editors and fields announce a change of their own as they start.
    if (type !== "input" && !isTrusted && !this.#touched) return

    const form = target.form ?? target.closest("form")
    this.#hold(this.frameTarget.contains(form) ? form : target)
  }

  touched({ isTrusted }) {
    if (isTrusted) this.#touched = true
  }

  release({ target }) {
    target.removeAttribute(UNSAVED)
  }

  // An answer that is already on its way is turned down.
  #hold(holder) {
    if (holder.getAttribute(UNSAVED) === "typed") return

    holder.setAttribute(UNSAVED, "typed")
    this.frameTarget.removeAttribute("refresh")
    if (this.#askedBy === "person") return

    this.#say(this.messageTarget, "")
    this.retryTarget.hidden = true
    // Stopping an answer that has begun to arrive is an error in Turbo. It is turned down when it's there.
    if (this.#arriving) return

    this.#askedBy = null
    this.#stop()
  }

  // Turbo drops a request when its frame is disabled, and asks for nothing until it is enabled.
  #stop(change) {
    this.#arriving = false
    this.frameTarget.disabled = true
    change?.()
    this.frameTarget.setAttribute("complete", "")
    this.frameTarget.disabled = false
  }

  get #unsaved() {
    return [...this.frameTarget.querySelectorAll(`[${UNSAVED}]`)]
  }

  get #leftAlone() {
    return this.#unsaved.length > 0
  }

  #unsavedIn(form) {
    return this.#unsaved.filter((holder) => holder === form || holder.form === form)
  }

  // Turbo waits for a repaint before it shows an answer, and someone may type in between.
  rendering({ target, detail }) {
    const { render } = detail
    const ours = target === this.frameTarget
    const askedBy = ours ? this.#askedBy : null
    detail.render = (...frames) => {
      if (ours) this.#sentBackToPage = this.#isThisPage(frames[1])
      if (ours && this.#sentBackToPage) return this.#sentBack = null
      if (askedBy === "page" && this.#leftAlone) return

      const place = [...target.querySelectorAll("form")].indexOf(this.#sentBack)
      if (ours) {
        this.#askedBy = null
        this.#shown = true
        this.#touched = false
      }
      render(...frames)
      this.#sentBack = null
      const form = target.querySelectorAll("form")[place]
      if (form) this.#hold(form)
    }
  }

  // An app that says no by going back to this page answers with our own placeholder. An answer that asks
  // for the address it came from would never end, so Turbo makes it an empty frame without an id.
  #isThisPage(answer) {
    return !answer.id || holdsPlaceholder(answer)
  }

  submitting({ detail: { formSubmission: { formElement } } }) {
    this.#sentBack = null
    if (formElement.closest("turbo-frame") === this.frameTarget) {
      this.#saving = formElement
      this.#say(this.messageTarget, "")
      this.retryTarget.hidden = true
    }
    this.#unsavedIn(formElement).forEach((holder) => holder.setAttribute(UNSAVED, "sent"))
  }

  // What someone typed after they pressed Save isn't saved. A form that comes back with an error
  // holds what they typed.
  submitted({ detail: { success, error, formSubmission: { formElement } } }) {
    const sent = this.#unsavedIn(formElement).filter((holder) => holder.getAttribute(UNSAVED) === "sent")
    if (success) {
      sent.forEach((holder) => holder.removeAttribute(UNSAVED))
    } else if (this.frameTarget.contains(formElement) && this.#asksForSomething(formElement)) {
      this.#sentBack = formElement
      this.#hold(formElement)
    } else {
      sent.forEach((holder) => holder.setAttribute(UNSAVED, "typed"))
    }
    if (error) this.#cantTellIfSaved(formElement)
  }

  // "Try again" would load the part, not save the form, and what someone typed would be gone.
  #cantTellIfSaved(form) {
    if (form !== this.#saving) return

    if (this.#asksForSomething(form)) this.#hold(form)
    // A redirect, such as to a sign-in page, gave the frame its address.
    this.#stop(() => this.frameTarget.src = this.#address ?? this.#servedUrl)
    this.#say(this.messageTarget, this.unsureValue)
  }

  #asksForSomething(form) {
    return [...form.elements].some(({ type }) => !["hidden", "submit", "button", "fieldset"].includes(type))
  }

  // The button stays where it is until there is something to show, so focus is never lost.
  retry() {
    if (this.frameTarget.hasAttribute("busy") || this.#arriving) return

    this.#say(this.messageTarget, "")
    this.frameTarget.hidden = false
    this.frameTarget.src = this.#address ?? this.srcValue
  }

  // An answer Turbo ignored leaves no trace. A lazy frame that hasn't been asked for still waits.
  #askAgain() {
    const frame = this.frameTarget
    if (frame.loading === "eager") {
      frame.src = frame.src
    } else {
      // Starts Turbo's watch for it scrolling into view over again.
      this.#withoutAsking(() => {
        frame.loading = "eager"
        frame.loading = "lazy"
      })
    }
  }

  // Turbo asks as soon as `loading` says eager, unless the frame is "complete".
  #withoutAsking(change) {
    this.frameTarget.setAttribute("complete", "")
    change()
    this.frameTarget.removeAttribute("complete")
  }

  // An answer without our frame, such as a sign-in page. Turbo would write "Content missing".
  missing(event) {
    if (event.target !== this.frameTarget) return

    event.preventDefault()
    this.#gotNothing()
  }

  #gotNothing() {
    if (this.#saving) return this.#cantTellIfSaved(this.#saving)

    // Turbo asked before this controller was here to see it.
    this.#address ??= this.#servedUrl
    this.#fail()
  }

  // Turbo does nothing with an answer that is empty, cut off halfway or not a page. One it
  // stopped itself, to ask again, is not a failure.
  async answered(event) {
    const { target, detail: { fetchResponse } } = event
    if (target !== this.frameTarget && target !== this.#saving) return

    if (target === this.frameTarget) {
      // `loaded` settles for every answer that was read to the end, also one that never loads the part.
      this.#arriving = true
      target.loaded.then(() => this.#arriving = false)
    }
    const html = await fetchResponse.responseHTML.catch(({ name }) => name === "AbortError")
    if (html) return

    if (target === this.frameTarget) this.#fail()
    // A stream is handled by then, and a save may well answer with nothing.
    else if (!fetchResponse.succeeded && !event.defaultPrevented) this.#cantTellIfSaved(target)
  }

  unreachable({ target }) {
    if (target === this.frameTarget) this.#fail()
  }

  // What loaded before stays. A placeholder goes, or it would promise something still on its way.
  #fail() {
    const unasked = this.#leftAlone && this.#askedBy === "page"
    this.#arriving = false
    this.#askedBy = null
    // A redirect, such as to a sign-in page, moved the frame. The next refresh, or the Back button,
    // asks our address again.
    if (this.#address === this.#servedUrl) this.#stop(() => this.frameTarget.src = this.#servedUrl)
    // Someone typed while a refresh was arriving.
    if (unasked) return

    // Turbo ignores a new address on a lazy frame whose first answer never fully came.
    this.#withoutAsking(() => this.frameTarget.loading = "eager")
    // Coming back with the Back button would ask again, over what someone typed.
    if (this.#leftAlone) this.frameTarget.setAttribute("complete", "")
    this.frameTarget.hidden = !this.#loaded
    this.#say(this.statusTarget, "")
    this.#say(this.messageTarget, this.failedValue)
    // It would empty the form someone typed in.
    this.retryTarget.hidden = this.#leftAlone
  }

  // A page refresh asks for what is already there, so a message that is showing isn't said again.
  get #askedByThePage() {
    return this.#loaded && this.#address === this.#servedUrl
  }

  #focusFrame() {
    this.frameTarget.tabIndex = -1
    this.frameTarget.focus()
  }

  // The server always sends the start: a placeholder, no message and no button. A frame gets here
  // when Turbo won't reload it: it hasn't loaded, someone used it, or its address is new.
  #keepWhatIsThere = (event) => {
    const { target, detail: { newElement } } = event
    if ([this.statusTarget, this.messageTarget, this.retryTarget].includes(target)) event.preventDefault()
    if (target !== this.frameTarget) return

    event.preventDefault()
    if (this.#leftAlone) return

    const src = newElement.getAttribute("src")
    if (src !== this.#served) {
      target.hidden = false
      target.src = this.#served = src
    } else if (this.#loaded && target.getAttribute("refresh") !== "morph" && target.src === this.#servedUrl) {
      // Everything someone typed here is saved, or gone from the page.
      target.setAttribute("refresh", "morph")
      target.reload()
    }
  }

  get #servedUrl() {
    return new URL(this.#served, document.baseURI).href
  }

  // Writing the same words again would say them again.
  #say(region, text) {
    if (region.textContent !== text) region.textContent = text
  }
}
