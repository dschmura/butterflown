require "rails_helper"

RSpec.describe "the PR cache cleanup workflow" do
  def workflow = load_workflow("pr_cache_cleanup.yml")

  def job = workflow.dig("jobs", "delete_pr_caches")

  it "runs when a pull request closes, merged or not, and at no other time" do
    expect(workflow_triggers(workflow)).to eq("pull_request" => { "types" => [ "closed" ] })
  end

  it "grants deleting caches to this one job, and nothing to any job added later" do
    expect(workflow["permissions"]).to eq({})
    expect(job["permissions"]).to eq("actions" => "write")
  end

  it "deletes only the caches saved under that pull request's own ref" do
    step = job["steps"].find { |candidate| candidate["run"].to_s.include?("gh cache delete") }

    expect(step.dig("env", "PR_REF")).to eq("refs/pull/${{ github.event.pull_request.number }}/merge")
    expect(step["run"]).to include('gh cache list --ref "$PR_REF"')
    expect(step["run"]).not_to include("${{")
    expect(step["shell"]).to eq("bash")
  end

  it "skips a fork's pull request, whose token cannot delete caches" do
    expect(job["if"]).to eq("github.event.pull_request.head.repo.full_name == github.repository")
  end
end
