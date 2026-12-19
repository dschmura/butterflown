# frozen_string_literal: true

# A holder that exists only in the test database, standing in for a fork's own model. See /docs/developer/stored-files.
class TestHolder < ApplicationRecord
  include HoldsFiles

  belongs_to :workspace, optional: true

  holds_file :recording, kinds: %i[audio video]
  holds_file :picture, kinds: %i[image]
  holds_file :caption, kinds: %i[caption]
  holds_files :photos, kinds: %i[image], labels: %w[front back], limit: 3
  holds_files :papers, kinds: %i[image pdf]

  def workspace_file_limits_apply? = true
end

class TestHolderPolicy < ApplicationPolicy
  def update? = can?(:manage_projects)
end

# The route a fork's own holder would have: its controller finds the holder through the workspace and includes ArrangesSet,
# or UploadsToSlot when it holds one file in each slot.
class TestHolderSlotUploadsController < ApplicationController
  include WorkspaceScoped
  include ArrangesSet

  private

  def slot_holder = TestHolder.where(workspace: @workspace).find(params[:test_holder_id])
end

# Made after the schema load, which would drop it, and dropped after the run, so no schema dump ever sees it.
# Not schema_ignored_tables: the schema cache reads that list too, and would hide the table from TestHolder.
module TestHolderTable
  def self.add
    ActiveRecord::Base.connection.create_table(:test_holders, if_not_exists: true) do |t|
      t.integer :workspace_id
      t.string :type
      t.timestamps
    end
  end

  def self.drop = ActiveRecord::Base.connection.drop_table(:test_holders, if_exists: true)
end

RSpec.configure do |config|
  config.before(:suite) { TestHolderTable.add }
  config.after(:suite) { TestHolderTable.drop }
end

# A holder with no workspace, found by nothing but its id: the request's workspace only signs the user in.
class TestLooseHolderSlotUploadsController < ApplicationController
  include WorkspaceScoped
  include UploadsToSlot

  private

  def slot_holder = TestHolder.where(workspace: nil).find(params[:test_loose_holder_id])
end

# A page with a form for each slot, and one with a set, so a system spec can audit what a holder's page renders.
class TestHoldersController < ApplicationController
  include WorkspaceScoped

  def slots_page
    holder = TestHolder.where(workspace: @workspace).find(params[:id])
    forms = %w[picture recording].map do |slot|
      { url: test_holder_slot_upload_path(workspace_slug: @workspace.slug, test_holder_id: holder.id, slot:), label: "Upload a #{slot}" }
    end
    render inline: "<h1>Slots</h1><% forms.each do |form| %><%= render 'stored_files/slot_field', **form %><% end %>",
           locals: { forms: }, layout: "application"
  end

  # Named HTML, since an inline render would answer the redirect after a form in Turbo's own format.
  def set_page
    holder = TestHolder.where(workspace: @workspace).find(params[:id])
    place = { workspace_slug: @workspace.slug, test_holder_id: holder.id, slot: "photos" }
    render inline: "<h1>Photos</h1><%= render 'stored_files/set', holder:, slot: 'photos', label: 'Photos', accept: 'image/*', upload_url:, file_url: %>",
           locals: { holder:, upload_url: test_holder_slot_upload_path(place), file_url: ->(stored_file) { test_holder_slot_file_path(place.merge(id: stored_file.id)) } },
           layout: "application", formats: [ :html ], content_type: "text/html"
  end
end
