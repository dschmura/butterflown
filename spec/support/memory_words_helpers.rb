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
    find("summary", text: label, exact_text: true).click
    write_words(label, with: with)
  end

  # From its thumbnail on a memory's or a reflection's form, and back to them all.
  def describe_photo(number, words)
    click_button step_text("describe_photo", number: number)
    fill_in form_text("alt_label"), with: words
    click_button step_text("done")
  end

  # On a photo's thumbnail on a memory's form.
  def from_the_menu_of(number, choice)
    click_button step_text("more", number: number)
    find("[role='menuitem']", text: step_text(choice), exact_text: true).click
  end

  # On a file, by the name it goes by on the form.
  def from_the_menu_on(name, choice)
    click_button step_text("more_file", name: name)
    find("[role='menuitem']", text: choice, exact_text: true).click
  end

  def caption_the_file(name, words)
    open_the_file(name)
    fill_in form_text("caption_label"), with: words
    click_button step_text("done")
  end

  # Once it is in: what is said under it goes then, which shortens the page, and a press near its end misses.
  def open_the_file(name)
    expect(page).to have_no_css("[data-memory-file] [data-file-adding]:not([hidden])", visible: :all, wait: 10)
    find("[data-memory-file] [data-photo-open][aria-label^='#{step_text("open_file", name: name)}']").click
  end

  # Its whole name: the writing's toolbar can show an Undo of its own.
  def undo_removing = "#{step_text('undo')} #{step_text('undo_what')}"

  # Every photo's description as the form holds it, shown or not.
  def photos_on_the_form
    page.evaluate_script("[...document.querySelectorAll('[data-memory-photo], [data-memory-new-photo]')].map((photo) => photo.querySelector('input[name$=\"[alt_text]\"]').value)")
  end

  # Through the chooser "Photos" opens, which the page keeps out of sight.
  def pick_photos(*paths)
    expect(page).to have_button(form_text("add.button"))
    find("[data-memory-form-target='picker']", visible: :all).set(paths)
  end

  # As a person drags a file from their desktop into the writing itself.
  def drop_into_the_words(path, type)
    page.execute_script(<<~JS, Base64.strict_encode64(File.binread(path)), File.basename(path), type)
      const bytes = Uint8Array.from(atob(arguments[0]), (letter) => letter.charCodeAt(0))
      const dropped = new DataTransfer()
      dropped.items.add(new File([bytes], arguments[1], { type: arguments[2] }))
      document.querySelector("lexxy-editor [contenteditable]").dispatchEvent(new DragEvent("drop", { bubbles: true, cancelable: true, dataTransfer: dropped }))
    JS
  end

  def form_row(name) = find("[data-memory-row='#{name}']")

  # Once it has finished opening, so what is measured in it holds still.
  def opened_form_dialog(id)
    dialog = find("##{id}[open]")
    panel = dialog.find("[data-modal-target='panel'][style*='transform: scale(1)']")
    panel.evaluate_async_script("Promise.all(this.getAnimations().map((animation) => animation.finished)).then(arguments[0], arguments[0])")
    dialog
  end

  # What someone chooses in a dialog, given back to the form with "Done".
  def in_form_row(name)
    form_row(name).find("button[aria-haspopup=dialog]").click
    dialog = opened_form_dialog("memory-#{name}-dialog")
    yield dialog
    dialog.click_button form_text("done")
    expect(page).to have_no_css("#memory-#{name}-dialog[open]")
  end

  # Behind "Change" beside the save button; anything more to say about that audience is said in the block.
  def choose_audience(audience)
    in_the_audience do |dialog|
      dialog.choose form_text("visibility.#{audience}")
      yield dialog if block_given?
    end
  end

  def in_the_audience
    click_button "#{form_text('change')} #{form_text('change_audience_what')}"
    dialog = opened_form_dialog("memory-audience")
    yield dialog
    dialog.click_button form_text("done")
    expect(page).to have_no_css("#memory-audience[open]")
  end
end

RSpec.configure do |config|
  config.include MemoryWordsHelpers, type: :system
  config.include MemoryWordsHelpers, type: :request
end
