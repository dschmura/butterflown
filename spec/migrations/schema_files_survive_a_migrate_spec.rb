require "rails_helper"

RSpec.describe "schema files after db:migrate in development", type: :task do
  def unchanged_by_a_dump
    script = Rails.root.join("spec/migrations/support/schema_format_probe.rb")
    output = IO.popen([ Rails.root.join("bin/rails").to_s, "runner", script.to_s ], err: [ :child, :out ], &:read)
    result = output[/^UNCHANGED_BY_A_DUMP (.+)$/, 1] or raise "the probe did not finish:\n#{output}"
    JSON.parse(result)
  end

  # A stale file here is rewritten by the next bin/rails db:migrate; commit what it writes.
  it "leaves the queue and cable schema files as committed" do
    expect(unchanged_by_a_dump).to include("queue" => true, "cable" => true).and(satisfy { |files| files.values.all? })
  end
end
