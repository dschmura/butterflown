### Fixed

- Escape closes one layer of a `ui :dropdown_menu`, `ui :context_menu` or `ui :menubar` at a time: a tooltip under the mouse, a submenu, the menu, then the dialog around it. A submenu the mouse opened closes when focus moves to another item.
