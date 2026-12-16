class Embed < ApplicationRecord
  # Reads an embed's title and thumbnail from its provider.
  class FetchJob < ApplicationJob
    self.enqueue_after_transaction_commit = true
    queue_as :low

    retry_on(Oembed::NoAnswer, wait: :polynomially_longer, attempts: 5) { |job, _error| job.arguments.first.lost!("unread") }

    def perform(embed)
      oembed = Oembed.new(embed.media)
      embed.learned!(title: oembed.title)
      keep_thumbnail(embed, oembed.thumbnail) unless embed.thumbnail_file
    rescue Oembed::Unavailable
      embed.lost!("unavailable")
    end

    private

    # Cleaned and served as any image is; bytes of another kind leave the embed without one.
    def keep_thumbnail(embed, bytes)
      embed.replace_thumbnail!(upload: bytes, uploader: nil) if bytes
    rescue HoldsFiles::WrongKind, ActiveRecord::RecordInvalid => error
      Rails.error.report(error, handled: true, severity: :warning, context: { embed_id: embed.id }, source: "embed.thumbnail")
    end
  end
end
