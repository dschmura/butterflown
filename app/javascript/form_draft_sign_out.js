// Signing out sweeps the tab-scoped drafts (form-draft storage "session"), so the words of an
// unsent memory never outlast the session that wrote them. Device-wide drafts are left alone.
function signingOut(form) {
  const method = form.querySelector("input[name='_method']")?.value
  return method === "delete" && new URL(form.action, window.location.origin).pathname === "/session"
}

export function sweepSessionDrafts() {
  try {
    const stale = []
    for (let i = 0; i < sessionStorage.length; i += 1) {
      const key = sessionStorage.key(i)
      if (key?.startsWith("draft:v1:") || key?.startsWith("form-draft-suppress:draft:v1:")) stale.push(key)
    }
    stale.forEach((key) => sessionStorage.removeItem(key))
  } catch {
    // A blocked store holds no drafts to sweep.
  }
}

document.addEventListener("submit", (event) => {
  if (event.target instanceof HTMLFormElement && signingOut(event.target)) sweepSessionDrafts()
})
