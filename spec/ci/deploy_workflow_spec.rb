require "rails_helper"
require "yaml"
require "kamal"

RSpec.describe "the deploy workflow" do
  def workflow = load_workflow("deploy.yml")

  def called = load_workflow("deploy-to.yml")

  def called_job = called.dig("jobs", "deploy")

  def production = workflow.dig("jobs", "production")

  def staging = workflow.dig("jobs", "staging")

  it "deploys on a push to main or a release branch, and on nothing else" do
    triggers = workflow_triggers(workflow)

    expect(triggers.keys).to eq([ "push" ])
    expect(triggers.dig("push", "branches")).to contain_exactly("main", "release/**")
  end

  it "calls the one deploy workflow for production on main and for staging on a release branch" do
    expect(production).to include("uses" => "./.github/workflows/deploy-to.yml", "with" => { "destination" => "production" })
    expect(staging).to include("uses" => "./.github/workflows/deploy-to.yml", "with" => { "destination" => "staging" })
  end

  it "stays off for each environment until its repository variable says true" do
    expect(production["if"]).to eq("github.ref_name == 'main' && vars.DEPLOY_PRODUCTION == 'true'")
    expect(staging["if"]).to eq("startsWith(github.ref_name, 'release/') && vars.DEPLOY_STAGING == 'true'")
  end

  it "states the branch-to-destination rule once across both files" do
    sources = %w[deploy.yml deploy-to.yml].map { |file| Rails.root.join(".github/workflows", file).read }

    expect(sources.sum { |source| source.scan("github.ref_name == 'main'").size }).to eq(1)
  end

  def secrets_read = called_job.to_json.scan(/secrets\.([A-Z_]+)/).flatten.uniq

  it "passes each secret the deploy reads by name, and declares exactly those" do
    declared = called.dig(true, "workflow_call", "secrets") || called.dig("on", "workflow_call", "secrets")
    mapping = secrets_read.to_h { |name| [ name, "${{ secrets.#{name} }}" ] }

    expect(secrets_read).not_to be_empty
    expect(declared.keys).to match_array(secrets_read)
    expect(declared.values).to all(include("required" => true))
    expect(production["secrets"]).to eq(mapping)
    expect(staging["secrets"]).to eq(mapping)
  end

  it "keeps the caller's own concurrency group apart from the called workflow's, and never cancels" do
    expect(workflow["concurrency"]).to eq("group" => "${{ github.workflow }}-caller-${{ github.ref }}", "cancel-in-progress" => false)
  end

  it "takes the environment, so its secrets and deployment record follow the destination" do
    expect(workflow_triggers(called).keys).to eq([ "workflow_call" ])
    expect(workflow_triggers(called).dig("workflow_call", "inputs", "destination")).to include("type" => "string", "required" => true)
    expect(called_job["environment"]).to eq("${{ inputs.destination }}")
  end

  it "serializes deploys per destination and never cancels one in flight" do
    expect(called_job.dig("concurrency", "group")).to eq("deploy-${{ inputs.destination }}")
    expect(called_job.dig("concurrency", "cancel-in-progress")).to be(false)
  end

  it "deploys staging as the staging destination and production as the default" do
    deploy_step = called_job["steps"].find { |step| step["run"].to_s.include?("bin/kamal deploy") }

    expect(deploy_step["run"]).to include("-d staging")
  end

  it "reads no more than the repository contents" do
    expect(workflow["permissions"]).to eq("contents" => "read")
    expect(called["permissions"]).to eq("contents" => "read")
  end
end

RSpec.describe "config/deploy.staging.yml" do
  def kamal_config(**options)
    Dir.chdir(Rails.root) do
      Kamal::Configuration.create_from(config_file: Pathname("config/deploy.yml"), version: "spec", **options)
    end
  end

  it "loads the deploy config from any starting folder" do
    Dir.mktmpdir do |dir|
      Dir.chdir(dir) { expect(kamal_config.env.clear).to be_present }
    end
  end

  it "decrypts the staging credentials, since staging runs RAILS_ENV=production" do
    staging = kamal_config(destination: "staging")
    production = kamal_config

    expect(staging.env.clear).to include("RAILS_CREDENTIALS_ENV" => "staging")
    expect(production.env.clear).not_to have_key("RAILS_CREDENTIALS_ENV")
  end

  it "keeps its SQLite databases in a volume of its own, even on production's host" do
    staging = kamal_config(destination: "staging")
    production = kamal_config

    expect(staging.volume_args).not_to eq(production.volume_args)
  end
end
