# frozen_string_literal: true

require "rails_helper"
require "open3"

RSpec.describe "Development session cookies", type: :config do
  def cookie_names_on(port)
    script = "puts Rails.configuration.x.session_cookie, Rails.application.config.session_options[:key]"
    clean = { "RAILS_ENV" => "development", "CODESPACES" => nil, "DEV_SERVER_PORT" => port, "PORT" => nil }
    output, status = Open3.capture2e(clean, "bin/rails", "runner", script, chdir: Rails.root.to_s)
    expect(status).to be_success, output
    output.lines.last(2).map(&:strip)
  end

  it "names both session cookies after the web server's port, so two clones on one machine keep separate sessions" do
    app_name = Rails.application.railtie_name.chomp("_application")

    expect(cookie_names_on("3100")).to eq([ "session_id_3100", "_#{app_name}_session_3100" ])
  end
end
