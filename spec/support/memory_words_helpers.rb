# frozen_string_literal: true

# A memory's words are a Lexxy editor, not a field: found by its label, written by typing into it.
module MemoryWordsHelpers
  def words_editor(label)
    find("lexxy-editor##{find('label', text: label, exact_text: true)[:for]}")
  end

  def write_words(label, with:)
    words_editor(label).find("[contenteditable='true']").click
    page.driver.browser.keyboard.type(with)
  end
end

RSpec.configure { |config| config.include MemoryWordsHelpers, type: :system }
