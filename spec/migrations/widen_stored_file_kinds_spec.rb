# frozen_string_literal: true

require "rails_helper"
require_relative "../../db/migrate/20261212130000_widen_stored_file_kinds"

# SQLite DDL is transactional, so what a down does here is undone by RSpec's per-example rollback.
RSpec.describe WidenStoredFileKinds do
  def known_kinds_constraint = ActiveRecord::Base.connection.check_constraints("stored_files").find { it.name == "stored_files_kind_known" }

  it "cannot run down once an audio or video row exists, saying so before it drops the constraint" do
    create(:stored_file, kind: "audio")

    expect { ActiveRecord::Migration.suppress_messages { described_class.new.down } }
      .to raise_error(ActiveRecord::IrreversibleMigration, /audio or video/)
    expect(known_kinds_constraint.expression).to include("'audio'")
  end

  it "runs down while only images and PDFs exist, narrowing the constraint" do
    create(:stored_file, kind: "pdf")

    ActiveRecord::Migration.suppress_messages { described_class.new.down }

    expect(known_kinds_constraint.expression).not_to include("'audio'")
  end
end
