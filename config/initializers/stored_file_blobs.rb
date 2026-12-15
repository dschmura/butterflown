# The stock routes stay for every other blob; a stored file's, and raw rich-text images, are refused on them. See /docs/developer/stored-files.
Rails.application.config.to_prepare do
  [ ActiveStorage::Blobs::RedirectController, ActiveStorage::Blobs::ProxyController,
    ActiveStorage::Representations::RedirectController, ActiveStorage::Representations::ProxyController ].each do |controller|
    controller.include RefusesStoredFileBlobs unless controller < RefusesStoredFileBlobs
  end
end
