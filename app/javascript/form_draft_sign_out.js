// Signing out clears every form draft on the device. Tab-kept drafts also go on any page whose session differs,
// or that has none (signed out in another tab, expired or revoked).
const DRAFT = "draft:v1:"
const SUPPRESS = "form-draft-suppress:draft:v1:"

function signingOut(form) {
  const method = form.querySelector("input[name='_method']")?.value
  return method === "delete" && new URL(form.action, window.location.origin).pathname === "/session"
}

export function sweepDrafts(store, keep = null) {
  try {
    const stale = []
    for (let i = 0; i < store.length; i += 1) {
      const key = store.key(i)
      const draft = key?.startsWith(DRAFT) ? key.slice(DRAFT.length) : key?.startsWith(SUPPRESS) ? key.slice(SUPPRESS.length) : null
      if (draft !== null && !(keep && draft.startsWith(`${keep}:`))) stale.push(key)
    }
    stale.forEach((key) => store.removeItem(key))
  } catch {
    // A blocked store holds no drafts to sweep.
  }
}

function storeOrNull(name) {
  try {
    return window[name]
  } catch {
    return null
  }
}

function sweepForThisPage() {
  const store = storeOrNull("sessionStorage")
  if (store) sweepDrafts(store, document.querySelector('meta[name="form-draft-session-scope"]')?.content)
}

document.addEventListener("submit", (event) => {
  if (!(event.target instanceof HTMLFormElement) || !signingOut(event.target)) return
  ;[ "localStorage", "sessionStorage" ].map(storeOrNull).forEach((store) => store && sweepDrafts(store))
})
document.addEventListener("turbo:load", sweepForThisPage)
sweepForThisPage()
