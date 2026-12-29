require "rails_helper"

# SQLite drops a column by copying the table and dropping the old one. Inside a transaction its foreign keys stay on, so the
# drop deletes every row elsewhere that points there with ON DELETE CASCADE. See /docs/developer/releasing.
RSpec.describe "Code smell: a migration that changes a table's columns can be rolled back" do
  # The ones before were on the live site already, where nobody rolls back past them.
  first_checked = "20261227170000"

  def changes_columns?(source) = source.match?(/^\s*(add_column|remove_column|remove_columns|add_reference|remove_reference|add_belongs_to|remove_belongs_to|add_timestamps|change_table)\b/)

  def outside_a_transaction?(source) = source.match?(/^\s*disable_ddl_transaction!/)

  it "runs outside a transaction, where the foreign keys can be turned off" do
    checked = Rails.root.glob("db/migrate/*.rb").select { |path| path.basename.to_s >= first_checked }

    trapped = checked.select { |path| changes_columns?(path.read) && !outside_a_transaction?(path.read) }.map { |path| path.basename.to_s }

    expect(checked).not_to be_empty
    expect(trapped).to be_empty, "Rolling these back would delete rows in other tables. Add disable_ddl_transaction! to each:\n  #{trapped.join("\n  ")}"
  end

  it "knows one that would delete rows from one that wouldn't" do
    adding = "def change\n    add_column :memories, :title, :string\n"

    expect(changes_columns?(adding)).to be(true)
    expect(outside_a_transaction?(adding)).to be(false)
    expect(outside_a_transaction?("  disable_ddl_transaction!\n\n#{adding}")).to be(true)
    expect(changes_columns?("create_table :photos do |t|\n      t.string :title\n")).to be(false)
  end
end
