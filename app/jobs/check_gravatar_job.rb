require "net/http"

class CheckGravatarJob < ApplicationJob
  class NoAnswer < StandardError; end

  UNREACHABLE = [ SocketError, SystemCallError, Timeout::Error, OpenSSL::SSL::SSLError, EOFError, Net::ProtocolError, Net::HTTPBadResponse, Net::HTTPHeaderSyntaxError ].freeze

  queue_as :default

  retry_on(NoAnswer, *UNREACHABLE, wait: :polynomially_longer, attempts: 5) do |job, error|
    Rails.error.report(error, handled: true, severity: :warning, context: { user_id: job.arguments.first.id }, source: "gravatar.check")
  end

  def perform(user)
    has_gravatar = gravatar_exists?(user.email_address)
    user.update_columns(has_gravatar: has_gravatar, updated_at: Time.current)
  end

  private

  def gravatar_exists?(email)
    hash = Digest::SHA256.hexdigest(EmailNormalizer.normalize(email))
    uri = URI("https://www.gravatar.com/avatar/#{hash}?d=404")
    response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 5, read_timeout: 5) do |http|
      http.head(uri.request_uri)
    end

    case response.code
    when "200" then true
    when "404" then false
    else raise NoAnswer, response.code
    end
  end
end
