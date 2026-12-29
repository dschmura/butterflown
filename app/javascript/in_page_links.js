// Turbo 8.0.23 loads the page again for a link to a place on it, and what
// people typed is lost. Cancelling turbo:click leaves the link to the browser.
document.addEventListener("turbo:click", (event) => {
  const to = new URL(event.detail.url)
  const samePage = to.origin === location.origin && to.pathname === location.pathname && to.search === location.search

  if (samePage && to.hash) event.preventDefault()
})
