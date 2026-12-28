# frozen_string_literal: true

# A memory's words are a Lexxy editor, not a field: found by its label, written by typing into it.
module MemoryWordsHelpers
  def form_text(key, **) = I18n.t("workspaces.memories.form.#{key}", **)

  def step_text(key, **) = form_text("photo_steps.#{key}", **)

  def words_editor(label)
    find("lexxy-editor##{find('label', text: label, exact_text: true)[:for]}")
  end

  def write_words(label, with:)
    words_editor(label).find("[contenteditable='true']").click
    page.driver.browser.keyboard.type(with)
  end

  # A comment's editor waits in a one-line box until it is pressed.
  def write_comment(label, with:)
    find("summary", text: label, exact_text: true).click if page.has_css?("summary", text: label, exact_text: true, wait: 1)
    write_words(label, with: with)
  end

  # Through the chooser "Photos" opens, which the page keeps out of sight.
  def pick_photos(*paths)
    expect(page).to have_button(form_text("add.button"))
    find("[data-memory-form-target='picker']", visible: :all).set(paths)
  end

  # Who sees a memory sits behind the line at the top of its form.
  def choose_audience(audience)
    panel = find("#memory-audience")
    panel.find("summary", match: :first).click unless panel[:open]
    choose I18n.t("workspaces.memories.form.visibility.#{audience}")
  end
end

RSpec.configure do |config|
  config.include MemoryWordsHelpers, type: :system
  config.include MemoryWordsHelpers, type: :request
end
