require "rails_helper"

RSpec.describe "A data table while the page refreshes itself", type: :system do
  def first_cells = page.all("tbody tr").map { |row| row.first("td").text }
  def page_label = find("[data-data-table-target=pageLabel]").text

  it "keeps the sort and the page" do
    visit "/rails/view_components/ui/data_table_component/paginated"
    click_button "Name"
    click_button "Next page"
    rows = first_cells
    label = page_label

    refresh_this_page

    expect(first_cells).to eq(rows)
    expect(page_label).to eq(label)
    expect(page).to have_css("th[aria-sort=ascending]", text: "Name")
  end

  it "keeps the search and its result" do
    visit "/rails/view_components/ui/data_table_component/default"
    find("input[type=search]").send_keys("ada")
    expect(first_cells).to eq([ "Ada Lovelace" ])

    refresh_this_page

    expect(find("input[type=search]").value).to eq("ada")
    expect(first_cells).to eq([ "Ada Lovelace" ])
  end

  it "returns to the original order on a third click" do
    visit "/rails/view_components/ui/data_table_component/default"
    original = first_cells

    2.times { click_button "Name" }
    expect(first_cells).not_to eq(original)
    click_button "Name"

    expect(first_cells).to eq(original)
  end
end
