### Fixed

- An action given to an item of `ui :dropdown_menu`, `ui :context_menu` or `ui :menubar` runs after the menu's own, so the menu closes. To keep the menu open, add `:capture:stop` to the action.
