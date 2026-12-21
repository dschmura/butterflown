### Changed

- A workspace with no hue of its own now follows your brand color (`_brand.css`) instead of sky blue, so on a fork whose brand is not sky, workspaces at the stored default hue 210 change color on sync; a picked hue other than 210 is kept.
- Links and interactive color are one step darker in the light theme (primary-900, hover primary-950), so they reach AAA on hovered and sunken surfaces; a fork with its own `_brand.css` gets the same step.
