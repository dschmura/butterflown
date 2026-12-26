### Fixed

- A `controller` or `action` in the `data:` of `ui :dropdown_menu` and `ui :context_menu` runs after the menu's own. It used to replace it, and the menu didn't open. A click outside closes the menu again if you had replaced that action.
