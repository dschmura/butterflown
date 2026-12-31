class Embed < ApplicationRecord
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

    def keep_thumbnail(embed, bytes)
      embed.replace_thumbnail!(upload: bytes, uploader: nil) if bytes && embed.workspace.storage_room_for?(bytes.size)
    rescue HoldsFiles::WrongKind, ActiveRecord::RecordInvalid => error
      Rails.error.report(error, handled: true, severity: :warning, context: { embed_id: embed.id }, source: "embed.thumbnail")
    end
  end
end
