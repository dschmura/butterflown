// A photo's date on a form: its fields, what they say and how they go to another. See /docs/developer/memories.

const fill = (pattern, values) => pattern.replace(/%\{(\w+)\}/g, (_token, name) => values[name])

function fieldsOf(photo) {
  const moment = photo.querySelector("[data-moment]")
  const [year, part, day, around] = ["[data-year]", "select", "[data-day]", "input[type=checkbox]"].map((field) => moment.querySelector(field))
  return { moment, year, part, day, around }
}

// What the page would say of the date in there, from the server's own words.
export function dateOf(photo) {
  const fields = fieldsOf(photo)
  const words = JSON.parse(fields.moment.dataset.moment)
  const choice = fields.part.selectedOptions[0]
  const [year, day] = [fields.year, fields.day].map((field) => field.value.trim())
  const byMonth = "month" in choice.dataset
  if (year && byMonth && day) return wholeDate(words.day, { B: choice.label, d: day.padStart(2, "0"), Y: year })

  const around = year && fields.around.checked
  const period = (around && words.seasons_within[fields.part.value]) || choice.label.trim()
  const date = period && year ? fill(words.within, { period, year }) : period || year
  return around ? fill(words.around, { date }) : date
}

const wholeDate = (format, values) => format.replace(/%([BdY])/g, (_token, name) => values[name])

const SEASONS = { 21: "spring", 22: "summer", 23: "autumn", 24: "winter" }

// Where a photo's date starts.
export const dateField = (photo) => photo.querySelector("[data-moment] [data-year]")

export function copyDate(from, to) {
  const [given, taking] = [from, to].map(fieldsOf)
  ;["year", "part", "day"].forEach((name) => { taking[name].value = given[name].value.trim() })
  taking.around.checked = given.around.checked
}

// From the text a date is kept as, like "1987-24~".
export function fillDate(photo, kept) {
  const [, year = "", part = "", day = "", around] = kept.match(/^(\d{4})(?:-(\d\d)(?:-(\d\d))?)?(~)?$/) ?? []
  const fields = fieldsOf(photo)
  fields.year.value = year
  fields.part.value = SEASONS[part] ?? part.replace(/^0/, "")
  fields.day.value = day.replace(/^0/, "")
  fields.around.checked = Boolean(around)
}
