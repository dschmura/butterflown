require "net/http"

class Embed < ApplicationRecord
  # Asks an embed's provider for its title and thumbnail. See /docs/developer/embeds.
  # Both addresses are on a fixed list of https hosts, and no redirect is followed, so an answer can't send us elsewhere.
  class Oembed
    class Unavailable < StandardError; end
    class NoAnswer < StandardError; end

    TIMEOUT = 5
    ANSWER_BYTES = 256.kilobytes
    THUMBNAIL_BYTES = 5.megabytes
    # YouTube answers 400 for a key it never gave, 401 for a video that may not be embedded, 403 for a private one.
    UNAVAILABLE = %w[400 401 403 404 410].freeze
    FAILURES = [ SocketError, SystemCallError, Timeout::Error, OpenSSL::SSL::SSLError, EOFError, Net::ProtocolError, Net::HTTPBadResponse, Net::HTTPHeaderSyntaxError ].freeze

    def initialize(media) = @media = media

    def title = answer["title"].then { it if it.is_a?(String) }

    # Bytes in memory, or nil for a missing, oversized or foreign one: a thumbnail never fails an embed.
    def thumbnail
      uri = URI.parse(answer["thumbnail_url"].to_s)
      return unless uri.is_a?(URI::HTTPS) && uri.port == 443 && uri.userinfo.nil? && uri.host.in?(@media.provider.thumbnail_hosts)

      StringIO.new(get(uri, limit: THUMBNAIL_BYTES))
    rescue URI::InvalidURIError, Unavailable, NoAnswer
      nil
    end

    private

    def answer
      @answer ||= JSON.parse(get(URI.parse(@media.oembed_url), limit: ANSWER_BYTES)).then { it.is_a?(Hash) ? it : raise(NoAnswer, "not an object") }
    rescue JSON::ParserError
      raise NoAnswer, "not JSON"
    end

    def get(uri, limit:)
      Timeout.timeout(TIMEOUT * 3) do
        Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: TIMEOUT, read_timeout: TIMEOUT, max_retries: 0) do |http|
          http.request(Net::HTTP::Get.new(uri, "Accept" => "application/json, image/*")) { |response| return body_of(response, limit) }
        end
      end
    rescue *FAILURES => error
      raise NoAnswer, error.class.name
    end

    def body_of(response, limit)
      raise Unavailable, response.code if response.code.in?(UNAVAILABLE)
      raise NoAnswer, response.code unless response.code == "200"

      body = +"".b
      response.read_body do |chunk|
        raise NoAnswer, "too large" if body.bytesize + chunk.bytesize > limit

        body << chunk
      end
      body
    end
  end
end
