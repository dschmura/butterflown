namespace :photo_originals do
  # deploy:check's originals check, run on the server against production's database, where it fails the same way.
  # See /docs/developer/memories.
  desc "Fail if any photo original was encrypted with a key this app no longer has"
  task check_keys: :environment do
    count = MemoryResource::Photo::Original.unreadable_count
    abort format(DeployCheck::PHOTO_ORIGINALS_REFUSAL, count: count) if count.positive?

    puts "Every photo original's key is still held."
  end
end
