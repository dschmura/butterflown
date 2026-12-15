# frozen_string_literal: true

# A spec that runs the real media tools asks for them with `media_tools: %w[ffmpeg ...]` on its group, or
# `require_media_tools(*tools)` in an example. A tool that is missing skips it locally and fails it on GitHub Actions.
module MediaToolsGuard
  module_function

  def media_tools_verdict(tools, path:, github_actions:)
    missing = tools.reject { |tool| path.split(File::PATH_SEPARATOR).any? { File.executable?(File.join(it, tool)) } }
    return if missing.empty?

    [ github_actions.present? ? :fail : :skip, "#{missing.join(', ')} must be on the PATH (on GitHub Actions their absence fails)" ]
  end

  def media_tools_check(tools) = media_tools_verdict(Array(tools), path: ENV.fetch("PATH"), github_actions: ENV["GITHUB_ACTIONS"])

  def require_media_tools(*tools)
    action, message = media_tools_check(tools)
    action == :fail ? raise(message) : (skip(message) if action)
  end
end

RSpec.configure do |config|
  config.include MediaToolsGuard
  config.before(:context, :media_tools) { require_media_tools(*self.class.metadata[:media_tools]) }
end
