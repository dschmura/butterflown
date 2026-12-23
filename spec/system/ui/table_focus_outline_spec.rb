require "rails_helper"

RSpec.describe "Focus outlines in tables", type: :system do
  it "are not cut off on a table's sideways scroll area" do
    sign_in_via_cookie(create(:user, :operator))
    visit operations_workspaces_path
    tab_until_focused "[role=region]:has(> table)"

    expect(outline_is_cut_off?).to be(false)
  end

  it "are not cut off on a header link that sorts, scrolled fully into view" do
    sign_in_via_cookie(create(:user, :operator))
    visit operations_activity_logs_path
    tab_until_focused "thead a"

    expect(outline_is_cut_off?).to be(false)
  end

  it "are not cut off on a data table's sort button" do
    visit "/rails/view_components/ui/data_table_component/default"
    tab_until_focused "th button"

    expect(outline_is_cut_off?).to be(false)
  end
end
