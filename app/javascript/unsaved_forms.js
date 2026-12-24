// A morphing refresh leaves a form alone from its first change until it is sent.
// The whole form is kept, since a picker's hidden input never looks changed.
const changed = new WeakSet()

export const hasUnsavedChanges = (element) => changed.has(element)

const markChanged = ({ target }) => changed.add(target.form ?? target.closest("form") ?? target)

document.addEventListener("input", markChanged)
document.addEventListener("change", markChanged)

// The editor also emits this while loading, before anyone has touched it.
document.addEventListener("lexxy:change", (event) => {
  if (event.target.contains(document.activeElement)) markChanged(event)
})

document.addEventListener("reset", ({ target }) => changed.delete(target))
document.addEventListener("turbo:submit-end", ({ target, detail }) => {
  if (detail.fetchResponse) changed.delete(target)
})

// A field can sit outside its form and join it by `form=`. A label has a `form` too, but isn't one of its elements.
const isKept = (element) =>
  changed.has(element) || (changed.has(element.form) && [ ...element.form.elements ].includes(element))

// No newElement means the server removed the form, and that still happens.
document.addEventListener("turbo:before-morph-element", (event) => {
  if (event.detail.newElement && isKept(event.target)) event.preventDefault()
})
