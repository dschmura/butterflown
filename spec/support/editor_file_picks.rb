# frozen_string_literal: true

# Picks files through the document editor's toolbar, as a person's file picker does.
module EditorFilePicks
  # Lexxy removes the input it adds after one second, which a busy machine can outlast, so the last one stays until the next pick.
  KEEP_THE_NEW_INPUT = <<~JS
    document.querySelectorAll("lexxy-editor input[type='file']").forEach((input) => Element.prototype.remove.call(input))
    HTMLInputElement.prototype.remove = function () { if (this.type !== "file") Element.prototype.remove.call(this) }
  JS

  def add_files_through_editor(*paths)
    page.execute_script(KEEP_THE_NEW_INPUT)
    find("lexxy-editor button[name='file']").click
    find("lexxy-editor input[type='file']", visible: :all).set(paths)
  end
end
