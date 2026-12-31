# frozen_string_literal: true

# The stored files fixtures' bytes, and a file made ready from them, shared by the stored file specs.
module StoredFileFixtures
  def fixture_bytes(name) = File.binread(Rails.root.join("spec/fixtures/files/stored_files", name))

  # Taken through the real job, so its file, sized copies and sealed original are what serving sees.
  def ready_stored_file(fixture = "gps.jpg", **attributes)
    stored_file, revision = processing_upload(fixture_bytes(fixture), **attributes)
    stored_file.process(revision)
    stored_file.reload
  end

  def processing_upload(bytes = fixture_bytes("gps.jpg"), **attributes)
    stored_file = FactoryBot.create(:stored_file, **attributes).seal_upload!(StringIO.new(bytes))
    [ stored_file, stored_file.begin_processing! ]
  end

  # A raw upload as the version before sealing stored it. It skips the validation, which refuses one now.
  def hold_raw_upload_from_before(stored_file, bytes = fixture_bytes("gps.jpg"), declared: "image/jpeg")
    stored_file.upload = { io: StringIO.new(bytes), filename: "upload", content_type: declared, identify: false }
    stored_file.save!(validate: false)
    stored_file.reload
  end

  def files_under(root) = Dir.glob("#{root}/**/*").select { File.file?(it) }

  # A storage root of its own, because parallel workers share the test service's and would change what is in it.
  def with_own_storage
    service = ActiveStorage::Blob.service
    shared = service.root
    Dir.mktmpdir do |root|
      service.root = root
      yield root
    end
  ensure
    service.root = shared
  end

  # A disk that fills before the sealed bytes are written; anything else is still stored.
  def refuse_sealed_bytes
    allow(ActiveStorage::Blob.service).to receive(:upload).and_wrap_original do |original, *args, **options|
      options[:content_type] == StoredFile::Original::STORED_AS[:content_type] ? raise(Errno::ENOSPC) : original.call(*args, **options)
    end
  end

  def accept_sealed_bytes = allow(ActiveStorage::Blob.service).to receive(:upload).and_call_original

  def files_holding(bytes, root) = files_under(root).select { File.binread(it).include?(bytes) }

  def stored_nodes(document) = document.reload.body.body.fragment.find_all("action-text-attachment")

  # Request specs: the serving route for a stored file, by its signed id.
  def served_path(stored_file, **params) = stored_file_path(stored_file.signed_id(purpose: :stored_file), **params)

  def leave_room_for(workspace, bytes)
    allow(StoredFiles.config).to receive(:workspace_storage).and_return(workspace.storage_used + bytes)
  end

  # Video is on (config/stored_files.yml); these say which way an example means it, whatever the file says.
  def switch_video_on = switch_video(true)

  def switch_video_off = switch_video(false)

  def switch_video(enabled)
    allow(StoredFiles.config.video).to receive(:[]).and_call_original
    allow(StoredFiles.config.video).to receive(:[]).with(:enabled).and_return(enabled)
  end

  # Request specs: a document's reader page, parsed.
  def page_of(resource)
    get workspace_project_resource_path(resource.project.workspace, resource.project, resource)
    Nokogiri::HTML5(response.body)
  end

  # Request specs: the app called directly, its body read piece by piece (given to the block) and closed, and its headers
  # answered as it sent them; the test client rewrites Content-Length and would hold the whole body.
  def headers_the_app_sends(path, range: nil, &)
    cookie = cookies.to_hash.map { |name, value| "#{name}=#{value}" }.join("; ")
    env = { "HTTP_COOKIE" => cookie, "HTTP_HOST" => "www.example.com", "HTTP_RANGE" => range }.compact
    _status, headers, body = Rails.application.call(Rack::MockRequest.env_for(path, env))
    body.each { |piece| yield piece if block_given? }
    headers
  ensure
    body&.close
  end
end
