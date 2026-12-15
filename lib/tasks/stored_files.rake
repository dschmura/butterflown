namespace :stored_files do
  desc "Stop if any stored file's original was sealed with a key this app no longer has"
  task check_keys: :environment do
    count = StoredFile::Original.unreadable_count
    abort format(DeployCheck::ORIGINALS_REFUSAL, environment: Rails.env, count:) if count.positive?

    puts "Every original's key is still held."
  end
end
