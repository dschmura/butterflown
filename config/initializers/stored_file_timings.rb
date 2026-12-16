# Subscribed here and not in `to_prepare`, which would subscribe again at each code reload. See /docs/developer/stored-files.
{ "seal.stored_file" => "Sealed", "clean.stored_file" => "Cleaned" }.each do |name, done|
  ActiveSupport::Notifications.subscribe(name) do |event|
    id, kind, bytes = event.payload.values_at(:id, :kind, :bytes)
    Rails.logger.info("#{done} stored file #{id}: #{kind}, #{bytes} bytes, #{event.duration.round(1)} ms")
  end
end
