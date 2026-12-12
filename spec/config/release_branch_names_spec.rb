require "rails_helper"
require "release_flow"

load Rails.root.join("bin/branch-rules") unless defined?(BranchRules)

# A fork renames a branch in .release_flow.yml; the places that can't read that file must follow it.
RSpec.describe "the release flow's branch names" do
  def names = ReleaseFlow::Config.load(Rails.root)

  def flow_branches = [ names.integration_branch, names.production_branch, "release/**" ]

  def ruleset_targets(file) = JSON.parse(Rails.root.join("config/github/rulesets/#{file}").read).dig("conditions", "ref_name", "include")

  def branches_named_in(workflow)
    text = workflow.read
    listed = text.scan(/branches:\s*\[([^\]]*)\]/).flatten.flat_map { |list| list.split(",").map { |name| name.strip.delete("\"'") } }
    compared = text.scan(/(?:ref_name|base_ref|base\.ref)\s*==\s*'([^']+)'/).flatten
    checked_out = text.scan(/^\s*ref:\s*([^\s$]\S*)\s*$/).flatten
    listed + compared + checked_out
  end

  def workflows = Rails.root.glob(".github/workflows/*.yml")

  it "are the ones bin/branch-rules creates and protects" do
    expect([ BranchRules::INTEGRATION, BranchRules::PRODUCTION ]).to eq([ names.integration_branch, names.production_branch ])
  end

  it "are the ones each ruleset protects" do
    targets = %w[next.json main.json release.json].map { |file| ruleset_targets(file) }

    expect(targets).to eq([ [ "refs/heads/#{names.integration_branch}" ], [ "refs/heads/#{names.production_branch}" ], [ "refs/heads/release/**" ] ])
  end

  it "are the only branches a workflow names" do
    strays = workflows.flat_map { |workflow| (branches_named_in(workflow) - flow_branches).map { |name| "#{workflow.basename}: #{name}" } }

    expect(strays).to be_empty, "workflows name branches the flow doesn't:\n  #{strays.join("\n  ")}"
  end

  it "sees the branch names the workflows hold" do
    expect(workflows.sum { |workflow| branches_named_in(workflow).size }).to be > 10
  end
end
