// A photo's date on a form: the box it is in, what it says and how it goes to another. See /docs/developer/memories.

export const dateField = (photo) => photo.querySelector("input[name$='[taken_on]']")

export const dateOf = (photo) => dateField(photo).value.trim()

export const copyDate = (from, to) => fillDate(to, dateOf(from))

export function fillDate(photo, date) {
  dateField(photo).value = date
}
