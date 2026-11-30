// Tab-kept drafts (form-draft storage "session") never outlast the sign-in that wrote them: swept on sign-out,
// and on any page whose session differs, or that has none (signed out in another tab, expired or revoked).
const DRAFT = "draft:v1:"
const SUPPRESS = "form-draft-suppress:draft:v1:"

function signingOut(form) {
  const method = form.querySelector("input[name='_method']")?.value
  return method === "delete" && new URL(form.action, window.location.origin).pathname === "/session"
}

export function sweepSessionDrafts(keep = null) {
  try {
    const stale = []
    for (let i = 0; i < sessionStorage.length; i += 1) {
      const key = sessionStorage.key(i)
      const draft = key?.startsWith(DRAFT) ? key.slice(DRAFT.length) : key?.startsWith(SUPPRESS) ? key.slice(SUPPRESS.length) : null
      if (draft !== null && !(keep && draft.startsWith(`${keep}:`))) stale.push(key)
    }
    stale.forEach((key) => sessionStorage.removeItem(key))
  } catch {
    // A blocked store holds no drafts to sweep.
  }
}

function sweepForThisPage() {
  sweepSessionDrafts(document.querySelector('meta[name="form-draft-session-scope"]')?.content)
}

document.addEventListener("submit", (event) => {
  if (event.target instanceof HTMLFormElement && signingOut(event.target)) sweepSessionDrafts()
})
document.addEventListener("turbo:load", sweepForThisPage)
sweepForThisPage()
