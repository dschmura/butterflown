class Embed < ApplicationRecord
  # A site whose media may be embedded, and the addresses built from a media's key. See /docs/developer/embeds.
  # A pasted address only ever yields a key, so nothing else in it is stored, fetched or drawn.
  class Provider
    Media = Data.define(:provider, :key) do
      delegate :name, :label, :player_origin, to: :provider
      def page_url = provider.page_url(key)
      def player_url = provider.player_url(key)
      def oembed_url = "#{provider.oembed}?#{{ format: "json", url: page_url }.to_query}"
    end

    attr_reader :name, :label, :hosts, :oembed, :player_origin, :thumbnail_hosts, :referrer_policy

    def initialize(name:, label:, hosts:, oembed:, player_origin:, thumbnail_hosts:, key:, page:, player:, referrer_policy: "no-referrer")
      @name, @label, @hosts, @oembed, @player_origin, @thumbnail_hosts = name, label, hosts, oembed, player_origin, thumbnail_hosts
      @key, @page, @player, @referrer_policy = key, page, player, referrer_policy
    end

    def key_in(uri) = @key.call(uri, Rack::Utils.parse_query(uri.query))
    def page_url(key) = @page.call(key)
    def player_url(key) = "#{player_origin}#{@player.call(key)}"

    YOUTUBE_KEY = /\A[\w-]{11}\z/

    ALL = [
      # YouTube's player refuses to play (error 153) unless it is told the site, so it is told that and never the page.
      new(name: "youtube", label: "YouTube", referrer_policy: "strict-origin", hosts: %w[www.youtube.com youtube.com m.youtube.com youtu.be],
          oembed: "https://www.youtube.com/oembed", player_origin: "https://www.youtube-nocookie.com", thumbnail_hosts: %w[i.ytimg.com],
          key: ->(uri, query) {
            found = if uri.host == "youtu.be" then uri.path[%r{\A/([^/]+)/?\z}, 1]
            elsif uri.path == "/watch" then query["v"]
            else uri.path[%r{\A/(?:shorts|live|embed)/([^/]+)/?\z}, 1]
            end
            found if found.is_a?(String) && found.match?(YOUTUBE_KEY)
          },
          page: ->(key) { "https://www.youtube.com/watch?v=#{key}" }, player: ->(key) { "/embed/#{key}" }),
      # An unlisted video's address carries a second part, without which it does not play.
      new(name: "vimeo", label: "Vimeo", hosts: %w[vimeo.com www.vimeo.com],
          oembed: "https://vimeo.com/api/oembed.json", player_origin: "https://player.vimeo.com", thumbnail_hosts: %w[i.vimeocdn.com],
          key: ->(uri, _query) { uri.path[%r{\A/(\d{1,12}(?:/\h{6,20})?)/?\z}, 1] },
          page: ->(key) { "https://vimeo.com/#{key}" },
          player: ->(key) { id, unlisted = key.split("/"); "/video/#{id}?#{{ dnt: 1, h: unlisted }.compact.to_query}" }),
      new(name: "soundcloud", label: "SoundCloud", hosts: %w[soundcloud.com www.soundcloud.com m.soundcloud.com],
          oembed: "https://soundcloud.com/oembed", player_origin: "https://w.soundcloud.com", thumbnail_hosts: %w[i1.sndcdn.com],
          key: ->(uri, _query) { uri.path[%r{\A/([\w-]{1,100}/(?:sets/)?[\w-]{1,255})/?\z}, 1] },
          page: ->(key) { "https://soundcloud.com/#{key}" },
          player: ->(key) { "/player/?#{{ url: "https://soundcloud.com/#{key}", auto_play: false }.to_query}" })
    ].freeze

    def self.find(name) = ALL.find { it.name == name }

    # nil for anything but a plain https address on a provider's own host that names one media.
    def self.media_in(address)
      uri = URI.parse(address.to_s.strip)
      return unless uri.is_a?(URI::HTTPS) && uri.userinfo.nil? && uri.port == 443

      provider = ALL.find { uri.host&.downcase.in?(it.hosts) } or return
      uri.host = uri.host.downcase
      key = provider.key_in(uri)
      Media.new(provider:, key:) if key
    rescue URI::InvalidURIError, ArgumentError, Rack::QueryParser::ParameterTypeError, Rack::QueryParser::InvalidParameterError
      nil
    end
  end
end
