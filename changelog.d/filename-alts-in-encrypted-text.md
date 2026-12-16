### Fixed

- For a fork's own code: `bin/rails action_text:clear_filename_alts` also cleans encrypted rich text, which it used to skip without a word. If you already ran it and your app encrypts any rich text, run it again.
