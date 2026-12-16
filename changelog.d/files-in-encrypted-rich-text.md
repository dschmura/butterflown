### Fixed

- For a fork's own code: a model that writes files into encrypted rich text (`has_rich_text :notes, encrypted: true`) can be saved again with its files in place. The second save was refused with `:file_not_visible`, files taken out of the text were never removed, and other writing couldn't copy them. Files taken out of the text before this fix are still held, because the app can't tell them from files the model holds on purpose; remove one with `stored_file.release!`.
