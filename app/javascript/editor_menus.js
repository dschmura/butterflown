// Lexxy closes a toolbar's menu on Escape, a choice or another menu; a press anywhere else closes it too.
document.addEventListener("pointerdown", ({ target }) => {
  const pressed = target.closest?.("[data-dropdown-trigger], [data-dropdown-panel]")?.closest("lexxy-toolbar")

  document.querySelectorAll("lexxy-toolbar").forEach((toolbar) => {
    if (toolbar !== pressed) toolbar.closeDropdowns()
  })
})
