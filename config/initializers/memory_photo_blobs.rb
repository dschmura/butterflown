# The stock routes stay for avatars, logos and rich text; memory photos are refused on them.
# See /docs/developer/memories.
Rails.application.config.to_prepare do
  [ ActiveStorage::Blobs::RedirectController, ActiveStorage::Blobs::ProxyController,
    ActiveStorage::Representations::RedirectController, ActiveStorage::Representations::ProxyController ].each do |controller|
    controller.include RefusesMemoryPhotoBlobs unless controller < RefusesMemoryPhotoBlobs
  end
end

# Runs after action_text_rendering.rb's, so the words' own address is the one the editor gets.
Rails.application.config.to_prepare do
  ActionText::Attachment.prepend(WrittenWords::EditorUrl) unless ActionText::Attachment < WrittenWords::EditorUrl
end
