require "rails_helper"

# The page and each refresh of it are given the same change: one field moves out of its form and joins it by `form=`.
RSpec.describe "A page refreshing while a field outside its form is filled in", type: :system do
  def name_label = I18n.t("workspaces.projects.new.name_label")

  def move_name_field_out_of_its_form
    page.execute_script(<<~JS, name_label)
      const move = (body, label) => {
        const caption = [...body.querySelectorAll("main form label")].find((el) => el.textContent.includes(label))
        const form = caption.closest("form")
        const field = form.querySelector(`#${caption.htmlFor}`)
        form.id = "new-project"
        field.setAttribute("form", form.id)
        form.after(caption, field)
        return caption
      }
      const label = arguments[0]
      move(document.body, label)
      document.addEventListener("turbo:before-render", ({ detail }) => { move(detail.newBody, label).textContent = "Name, as served" })
    JS
  end

  it "keeps the words typed into it, and its label still follows the server" do
    workspace = create(:workspace, name: "Harbor")
    sign_in_new_owner_of(workspace)
    visit new_workspace_project_path(workspace)
    expect(page).to have_css("turbo-cable-stream-source[connected]", visible: :all, minimum: 2)
    expect(page).to have_no_css("turbo-cable-stream-source:not([connected])", visible: :all)
    move_name_field_out_of_its_form
    fill_in name_label, with: "Harvest supper"

    workspace.update!(name: "Harbor Collective")

    expect(page).to have_css("[id^='workspace-name-heading']", text: "Harbor Collective", wait: 15)
    expect(page).to have_field("Name, as served", with: "Harvest supper")
  end
end
