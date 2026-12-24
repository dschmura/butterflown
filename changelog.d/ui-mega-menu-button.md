### Fixed

- The button of `ui :mega_menu` no longer has `aria-haspopup`, which announced a menu where there is a list of links. A test that finds the button by it needs `aria-expanded` instead.
