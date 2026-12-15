# frozen_string_literal: true

require "rails_helper"

# No page renders a second rich-text field, so the spec renders one through the real helper and mounts it on the document page.
RSpec.describe "A rich-text editor with no upload route", type: :system do
  it "shows no attach control and ignores a dropped file, while the document editor keeps its own" do
    user = create(:user)
    workspace = user.workspaces.sole
    project = create(:project, workspace: workspace, created_by: user)
    sign_in_via_cookie(user)
    visit new_workspace_project_resource_path(workspace, project)
    expect(page).to have_css("lexxy-editor button[name='file']")
    html = ApplicationController.render(inline: %(<%= rich_textarea_tag("note", "<p>Hi</p>", id: "note_editor", "aria-label": "Note") %>))

    cdp_execute(<<~JS)
      const holder = document.createElement("div");
      holder.innerHTML = #{html.to_json};
      document.body.appendChild(holder);
    JS
    cdp_execute(<<~JS)
      const file = new File([new Uint8Array([1])], "dropped.pdf", { type: "application/pdf" });
      const transfer = new DataTransfer();
      transfer.items.add(file);
      const target = document.querySelector("#note_editor [contenteditable='true']");
      target.dispatchEvent(new DragEvent("drop", { dataTransfer: transfer, bubbles: true, cancelable: true }));
    JS

    expect(page).to have_css("lexxy-editor#note_editor [contenteditable='true']")
    expect(page).to have_no_css("lexxy-editor#note_editor button[name='file']", visible: :visible)
    expect(page).to have_no_css("lexxy-editor#note_editor button[name='image']", visible: :visible)
    expect(page).to have_no_css("lexxy-editor#note_editor figure")
    expect(page).to have_css("lexxy-editor:not(#note_editor) button[name='file']", visible: :visible)
  end
end
