namespace :stored_files do
  desc "Stop if any stored file's upload or original was sealed with a key this app no longer has"
  task check_keys: :environment do
    refused = StoredFile.where(state: "failed").where.not(original_key_fingerprint: nil).select { it.upload_sealed? && !it.upload_key_missing? }
    puts "Refused while their key was missing; clean each again with stored_file.reprocess!(by: stored_file.owner): #{refused.map(&:id).join(", ")}" if refused.any?

    lost = StoredFile::Original.unreadable.pluck(:id, :state)
    if lost.any?
      abort "#{format(DeployCheck::ORIGINALS_REFUSAL, environment: Rails.env, count: lost.size)}\nTheir ids: #{lost.map { |id, state| "#{id} (#{state})" }.join(", ")}"
    end

    puts "Every stored file's key is still held."
  end
end
