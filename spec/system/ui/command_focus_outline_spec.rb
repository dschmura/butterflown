require "rails_helper"

RSpec.describe "The command palette's search row", type: :system do
  def row_and_field
    cdp_evaluate(<<~JS)
      (() => {
        const field = document.querySelector("[role=combobox]")
        const row = field.parentElement
        const { outlineStyle, outlineWidth, outlineOffset } = getComputedStyle(row)
        return {
          outline: [ outlineStyle, outlineWidth, outlineOffset ],
          fieldOutline: getComputedStyle(field).outlineStyle,
          rowHeight: row.getBoundingClientRect().height,
          contentHeight: row.clientHeight,
          fieldHeight: field.getBoundingClientRect().height,
          hidden: row.scrollHeight - row.clientHeight
        }
      })()
    JS
  end

  it "shows one whole focus outline around a field of full height" do
    visit "/rails/view_components/ui/command_component/default"
    click_button "⌘K"
    expect(page).to have_css("[role=combobox]:focus")

    measured = row_and_field

    expect(measured["outline"]).to eq(%w[solid 2px -2px])
    expect(measured["fieldOutline"]).to eq("none")
    expect(measured["fieldHeight"]).to be >= 44
    expect(measured["contentHeight"]).to be >= measured["fieldHeight"]
  end
end
