# The stock routes stay for avatars, logos and rich text; memory photos are refused on them.
# See /docs/developer/memories.
Rails.application.config.to_prepare do
  [ ActiveStorage::Blobs::RedirectController, ActiveStorage::Blobs::ProxyController,
    ActiveStorage::Representations::RedirectController, ActiveStorage::Representations::ProxyController ].each do |controller|
    controller.include RefusesMemoryPhotoBlobs unless controller < RefusesMemoryPhotoBlobs
  end
end
