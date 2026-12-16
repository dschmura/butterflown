require "rails_helper"

RSpec.describe "Stored files", type: :request do
  include StoredFileFixtures

  def logo_with_member
    workspace = create(:workspace)
    member = add_member(workspace).user
    [ ready_stored_file(holder: workspace, workspace:, uploader: member), member ]
  end

  # A whole String of a stored file's bytes is what these specs forbid: only a download in pieces may happen.
  def refuse_whole_downloads
    allow_any_instance_of(ActiveStorage::Blob).to receive(:download).and_wrap_original do |original, *args, &block|
      raise "downloaded whole into a String" unless block

      original.call(*args, &block)
    end
  end

  describe "GET /files/:id" do
    it "tells the client the length of the file it sends, whole or as the original" do
      stored_file, member = logo_with_member
      sign_in(member)

      aggregate_failures do
        expect(headers_the_app_sends(served_path(stored_file))["content-length"]).to eq(stored_file.file.byte_size.to_s)
        expect(headers_the_app_sends(stored_file_original_path(stored_file.signed_id(purpose: :stored_file)))["content-length"]).to eq(fixture_bytes("gps.jpg").bytesize.to_s)
      end
    end

    it "serves a whole file straight from storage, in pieces and through no temporary file" do
      stored_file, member = logo_with_member
      expected = stored_file.file.download
      refuse_whole_downloads
      allow(Tempfile).to receive(:new).and_call_original
      sign_in(member)

      get served_path(stored_file)

      expect(response.body.b).to eq(expected.b)
      expect(Tempfile).not_to have_received(:new)
    end

    it "serves a whole file with the headers it always had" do
      stored_file, member = logo_with_member
      sign_in(member)

      get served_path(stored_file)

      aggregate_failures do
        expect(response).to have_http_status(:ok)
        expect(response.media_type).to eq("image/jpeg")
        expect(response.headers["Content-Security-Policy"]).to eq(StoredFilesController::SANDBOX_POLICY)
        expect(response.headers["Content-Disposition"]).to start_with("inline; filename=\"file.jpg\"")
        expect(response.headers["Cache-Control"]).to include("private", "no-store")
        expect(response.headers["X-Content-Type-Options"]).to eq("nosniff")
        expect(response.headers["Accept-Ranges"]).to eq("bytes")
        expect(response.headers["Content-Range"]).to be_nil
      end
    end

    it "serves several ranges as the whole file, in pieces, under the same headers" do
      stored_file, member = logo_with_member
      expected = stored_file.file.download
      refuse_whole_downloads
      sign_in(member)

      get served_path(stored_file), headers: { "Range" => "bytes=0-9,20-29" }

      aggregate_failures do
        expect(response).to have_http_status(:ok)
        expect(response.body.b).to eq(expected.b)
        expect(response.media_type).to eq("image/jpeg")
        expect(response.headers["Content-Security-Policy"]).to eq(StoredFilesController::SANDBOX_POLICY)
        expect(response.headers["Content-Disposition"]).to start_with("inline; filename=\"file.jpg\"")
        expect(response.headers["Cache-Control"]).to include("private", "no-store")
        expect(response.headers["X-Content-Type-Options"]).to eq("nosniff")
        expect(response.headers["Accept-Ranges"]).to eq("bytes")
        expect(response.headers["Content-Range"]).to be_nil
      end
    end

    it "reads a single range, even one covering the whole file, in pieces of a fixed size" do
      stored_file, member = logo_with_member
      expected = stored_file.file.download
      stub_const("StoredFilesController::CHUNK_BYTES", 1000)
      asked = []
      allow_any_instance_of(ActiveStorage::Blob).to receive(:download_chunk).and_wrap_original { |original, range| original.call(range).tap { asked << range } }
      sign_in(member)

      get served_path(stored_file), headers: { "Range" => "bytes=0-" }

      aggregate_failures do
        expect(response).to have_http_status(:partial_content)
        expect(response.headers["Content-Range"]).to eq("bytes 0-#{expected.bytesize - 1}/#{expected.bytesize}")
        expect(response.body.b).to eq(expected.b)
        expect(asked.size).to be > 1
        expect(asked.map(&:size)).to all(be <= 1000)
        expect(headers_the_app_sends(served_path(stored_file), range: "bytes=0-")["content-length"]).to eq(expected.bytesize.to_s)
        expect(headers_the_app_sends(served_path(stored_file), range: "bytes=5-14")["content-length"]).to eq("10")
      end
    end

    it "serves a ready file to someone the holder lets see it" do
      stored_file, member = logo_with_member
      sign_in(member)

      get served_path(stored_file)

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq("image/jpeg")
      expect(Digest::SHA256.hexdigest(response.body)).to eq(Digest::SHA256.hexdigest(stored_file.file.download))
    end

    it "keeps the file out of every cache, refuses sniffing and names it neutrally" do
      stored_file, member = logo_with_member
      stored_file.file.blob.update!(filename: "holiday-at-home.jpg")
      sign_in(member)

      get served_path(stored_file)

      expect(response.headers["Cache-Control"]).to include("private", "no-store")
      expect(response.headers["X-Content-Type-Options"]).to eq("nosniff")
      expect(response.headers["Content-Disposition"]).to eq(%(inline; filename="file.jpg"; filename*=UTF-8''file.jpg))
    end

    it "answers one byte range with 206 and the range's bytes" do
      stored_file, member = logo_with_member
      sign_in(member)

      get served_path(stored_file), headers: { "Range" => "bytes=0-9" }

      expect(response).to have_http_status(:partial_content)
      expect(response.headers["Content-Range"]).to eq("bytes 0-9/#{stored_file.file.byte_size}")
      expect(response.headers["Accept-Ranges"]).to eq("bytes")
      expect(response.body.b).to eq(stored_file.file.download.byteslice(0, 10))
    end

    it "answers several ranges with the whole file" do
      stored_file, member = logo_with_member
      sign_in(member)

      get served_path(stored_file), headers: { "Range" => "bytes=0-9,20-29" }

      expect(response).to have_http_status(:ok)
      expect(response.body.bytesize).to eq(stored_file.file.byte_size)
    end

    it "answers several overlapping ranges with the whole file, not a refusal" do
      stored_file, member = logo_with_member
      sign_in(member)

      get served_path(stored_file), headers: { "Range" => "bytes=0-,0-" }

      expect(response).to have_http_status(:ok)
      expect(response.body.bytesize).to eq(stored_file.file.byte_size)
    end

    it "refuses a range past the end of the file" do
      stored_file, member = logo_with_member
      sign_in(member)

      get served_path(stored_file), headers: { "Range" => "bytes=#{stored_file.file.byte_size + 10}-" }

      expect(response).to have_http_status(:range_not_satisfiable)
      expect(response.headers["Content-Range"]).to eq("bytes */#{stored_file.file.byte_size}")
    end

    it "serves the sized copy the job made" do
      stored_file, member = logo_with_member
      sign_in(member)

      get served_path(stored_file, size: 640)

      expect(response).to have_http_status(:ok)
      expect(Digest::SHA256.hexdigest(response.body)).to eq(Digest::SHA256.hexdigest(stored_file.sized(640).image.download))
      expect(response.headers["Content-Disposition"]).to start_with(%(inline; filename="file.jpg"))
    end

    it "serves only the four stored widths" do
      stored_file, member = logo_with_member
      sign_in(member)

      get served_path(stored_file, size: 500)

      expect(response).to have_http_status(:not_found)
    end

    it "never makes a sized copy on request" do
      stored_file, member = logo_with_member
      stored_file.sized(640).image.record.destroy!
      sign_in(member)

      get served_path(stored_file, size: 640)

      expect(response).to have_http_status(:not_found)
      expect(stored_file.file.blob.variant_records.where(variation_digest: stored_file.sized(640).variation.digest)).to be_empty
    end

    describe "a recording" do
      it "serves a cleaned recording as file.m4a, in the type the player asked for" do
        uploader = create(:user)
        stored_file = create(:stored_file, kind: "audio", state: "ready", uploader:)
        stored_file.file.attach(io: StringIO.new("not really audio"), filename: "file.m4a", content_type: "audio/mp4")
        sign_in(uploader)

        get served_path(stored_file)

        expect(response).to have_http_status(:ok)
        expect(response.media_type).to eq("audio/mp4")
        expect(response.headers["Content-Disposition"]).to eq(%(inline; filename="file.m4a"; filename*=UTF-8''file.m4a))
      end
    end

    describe "a video" do
      it "serves a cleaned video as file.mp4" do
        uploader = create(:user)
        stored_file = create(:stored_file, kind: "video", state: "ready", uploader:)
        stored_file.file.attach(io: StringIO.new("not really video"), filename: "file.mp4", content_type: "video/mp4")
        sign_in(uploader)

        get served_path(stored_file)

        expect(response).to have_http_status(:ok)
        expect(response.headers["Content-Disposition"]).to eq(%(inline; filename="file.mp4"; filename*=UTF-8''file.mp4))
      end

      it "downloads a QuickTime original as original.mov" do
        uploader = create(:user)
        stored_file = create(:stored_file, kind: "video", state: "ready", uploader:, original_content_type: "video/quicktime")
        stored_file.original.attach(io: StringIO.new(StoredFile::Original.encrypt("not really video", stored_file_id: stored_file.id)), **StoredFile::Original::STORED_AS)
        sign_in(uploader)

        get stored_file_original_path(stored_file.signed_id(purpose: :stored_file))

        expect(response).to have_http_status(:ok)
        expect(response.headers["Content-Disposition"]).to start_with(%(attachment; filename="original.mov"))
      end
    end

    it "names a download with a real extension for every type a stored file takes" do
      extensions = StoredFile::CONTENT_TYPES_BY_KIND.values.flatten.index_with { StoredFilesController::EXTENSIONS[it] }

      expect(extensions.select { |_, extension| extension.blank? || extension == "bin" }.keys).to be_empty
    end

    describe "a PDF" do
      include QpdfHelpers

      def ready_pdf(uploader)
        stored_file = create(:stored_file, kind: "pdf", uploader:)
        stored_file.seal_upload!(StringIO.new(sample_pdf))
        stored_file.process(stored_file.begin_processing!)
        stored_file.reload
      end

      it "serves a cleaned PDF as an attachment named file.pdf, refusing sniffing" do
        uploader = create(:user)
        stored_file = ready_pdf(uploader)
        sign_in(uploader)

        get served_path(stored_file)

        expect(response).to have_http_status(:ok)
        expect(response.media_type).to eq("application/pdf")
        expect(response.headers["Content-Disposition"]).to eq(%(attachment; filename="file.pdf"; filename*=UTF-8''file.pdf))
        expect(response.headers["X-Content-Type-Options"]).to eq("nosniff")
        expect(response.body.b).to eq(stored_file.file.download)
      end

      it "answers not found for a sized copy of a PDF, which has none" do
        uploader = create(:user)
        stored_file = ready_pdf(uploader)
        sign_in(uploader)

        get served_path(stored_file, size: StoredFile::DOCUMENT_SIZE)

        expect(response).to have_http_status(:not_found)
      end
    end

    it "answers not found to someone the holder does not let see it" do
      stored_file, _member = logo_with_member
      sign_in(create(:user))

      get served_path(stored_file)

      expect(response).to have_http_status(:not_found)
    end

    it "serves an unclaimed file to its uploader alone" do
      uploader = create(:user)
      stored_file = ready_stored_file(uploader:)
      sign_in(create(:user))

      get served_path(stored_file)

      expect(response).to have_http_status(:not_found)
    end

    it "serves an unclaimed file to its uploader" do
      uploader = create(:user)
      stored_file = ready_stored_file(uploader:)
      sign_in(uploader)

      get served_path(stored_file)

      expect(response).to have_http_status(:ok)
    end

    it "answers not found for a file that is not ready, even with bytes attached" do
      stored_file, member = logo_with_member
      stored_file.update_columns(state: "processing")
      sign_in(member)

      get served_path(stored_file)

      expect(response).to have_http_status(:not_found)
    end

    it "answers not found for an id that is not the file's signed id" do
      stored_file, member = logo_with_member
      sign_in(member)

      get stored_file_path(stored_file.id)

      expect(response).to have_http_status(:not_found)
    end

    it "answers not found for the signed id of the file's own blob" do
      stored_file, member = logo_with_member
      sign_in(member)

      get stored_file_path(stored_file.file.blob.signed_id)

      expect(response).to have_http_status(:not_found)
    end

    it "answers not found for another model's signed id, even under the same purpose and id" do
      stored_file, member = logo_with_member
      sign_in(member)
      other = build_stubbed(:user, id: stored_file.id)

      get stored_file_path(other.signed_id(purpose: :stored_file))

      expect(response).to have_http_status(:not_found)
    end

    it "sends a visitor to sign in" do
      stored_file, _member = logo_with_member

      get served_path(stored_file)

      expect(response).to redirect_to(new_session_path)
    end
  end

  describe "GET /files/:id/original" do
    def original_path_for(stored_file) = stored_file_original_path(stored_file.signed_id(purpose: :stored_file))

    it "serves the original as an attachment to its original-holder" do
      stored_file, uploader = logo_with_member
      sign_in(uploader)

      get original_path_for(stored_file)

      expect(response).to have_http_status(:ok)
      expect(response.headers["Content-Disposition"]).to start_with(%(attachment; filename="original.jpg"))
      expect(response.media_type).to eq("image/jpeg")
      expect(response.headers["Cache-Control"]).to include("private", "no-store")
      expect(response.headers["X-Content-Type-Options"]).to eq("nosniff")
      expect(Digest::SHA256.hexdigest(response.body)).to eq(Digest::SHA256.hexdigest(fixture_bytes("gps.jpg")))
    end

    it "refuses a user past 20 downloads in 3 minutes with a plain 429, sending no bytes" do
      stored_file, uploader = logo_with_member
      sign_in(uploader)
      allow(Rails.cache).to receive(:increment).and_return(21)

      get original_path_for(stored_file)

      expect(response).to have_http_status(:too_many_requests)
      expect(response.body).to eq(I18n.t("stored_files.originals.rate_limited"))
      expect(response.headers["Content-Disposition"]).to be_nil
    end

    it "counts each user's downloads apart" do
      stored_file, uploader = logo_with_member
      sign_in(uploader)
      allow(Rails.cache).to receive(:increment).and_call_original

      get original_path_for(stored_file)

      expect(Rails.cache).to have_received(:increment).with(a_string_including("stored_file_originals", uploader.id.to_s), 1, anything)
    end

    it "serves the original opened in pieces, never as one decrypted String" do
      stored_file, uploader = logo_with_member
      allow(StoredFile::Original).to receive(:decrypt).and_call_original
      allow(StoredFile::Original).to receive(:decrypt_file).and_call_original
      sign_in(uploader)

      get original_path_for(stored_file)

      aggregate_failures do
        expect(StoredFile::Original).to have_received(:decrypt_file).once
        expect(StoredFile::Original).not_to have_received(:decrypt)
        expect(response.body.b).to eq(fixture_bytes("gps.jpg").b)
      end
    end

    it "keeps the decrypted original from having a name on disk while it is sent" do
      stored_file, uploader = logo_with_member
      opened = nil
      allow(StoredFile::Original).to receive(:decrypt_file).and_wrap_original { |original, *args, **options| original.call(*args, **options).tap { opened = it } }
      sign_in(uploader)
      named_while_sent = []

      headers_the_app_sends(original_path_for(stored_file)) { named_while_sent << opened.stat.nlink.positive? }

      expect(named_while_sent).to eq([ false ])
    end

    it "serves an SVG original's own bytes as original.svg" do
      stored_file, uploader = logo_with_member
      svg = %(<svg xmlns="http://www.w3.org/2000/svg"><script>alert(1)</script></svg>)
      stored_file.update!(original_content_type: "image/svg+xml")
      sealed = StoredFile::Original.encrypt(svg, stored_file_id: stored_file.id)
      stored_file.original.blob.upload(StringIO.new(sealed))
      stored_file.original.blob.update!(checksum: OpenSSL::Digest::MD5.base64digest(sealed), byte_size: sealed.bytesize)
      sign_in(uploader)

      get original_path_for(stored_file)

      expect(response.headers["Content-Disposition"]).to start_with(%(attachment; filename="original.svg"))
      expect(response.body).to eq(svg)
    end

    it "answers not found for a ready file with no original attached" do
      stored_file, uploader = logo_with_member
      stored_file.original.purge
      sign_in(uploader)

      get original_path_for(stored_file)

      expect(response).to have_http_status(:not_found)
    end

    it "answers not found once the original is removed, and still serves the file" do
      stored_file, uploader = logo_with_member
      stored_file.remove_original!
      sign_in(uploader)

      get original_path_for(stored_file)
      expect(response).to have_http_status(:not_found)

      get served_path(stored_file)
      expect(response).to have_http_status(:ok)
    end

    it "serves the earlier cleaned file after a removal and a refused second cleaning, in either order" do
      removed_first, uploader = logo_with_member
      refused_first = ready_stored_file(holder: removed_first.holder, workspace: removed_first.workspace, uploader:)
      allow(StoredFile::Cleaning).to receive(:clean_image).and_raise(StoredFile::Cleaning::Refused.new(:not_cleaned))
      [ removed_first, refused_first ].each { it.reprocess!(by: uploader) }
      removed_first.remove_original!
      [ removed_first, refused_first ].each { it.process(it.revision) }
      refused_first.remove_original!
      sign_in(uploader)

      statuses = [ removed_first, refused_first ].map do |stored_file|
        get served_path(stored_file)
        response.status
      end

      expect(statuses).to eq([ 200, 200 ])
    end

    it "refuses the original to a member who sees the file" do
      stored_file, _uploader = logo_with_member
      colleague = add_member(stored_file.holder).user
      sign_in(colleague)

      get original_path_for(stored_file)

      expect(response).to have_http_status(:not_found)
    end

    it "answers not found, with no body, for an original whose sealed bytes fail their tag" do
      stored_file, uploader = logo_with_member
      sealed = StoredFile::Original.encrypt("bytes", stored_file_id: stored_file.id).b.tap { it.setbyte(-1, it.getbyte(-1) ^ 1) }
      stored_file.original.blob.upload(StringIO.new(sealed))
      stored_file.original.blob.update!(checksum: OpenSSL::Digest::MD5.base64digest(sealed), byte_size: sealed.bytesize)
      allow(Rails.logger).to receive(:warn)
      sign_in(uploader)

      get original_path_for(stored_file)

      expect(response).to have_http_status(:not_found)
      expect(response.body).to be_empty
      expect(Rails.logger).to have_received(:warn).with(/stored file #{stored_file.id}.*not ours, or changed/)
    end

    it "answers not found, with no body, for an original whose stored bytes changed after sealing" do
      stored_file, uploader = logo_with_member
      stored_file.original.blob.upload(StringIO.new("x" * 64))
      allow(Rails.logger).to receive(:warn)
      sign_in(uploader)

      get original_path_for(stored_file)

      expect(response).to have_http_status(:not_found)
      expect(response.body).to be_empty
      expect(Rails.logger).to have_received(:warn).with(/stored file #{stored_file.id}.*changed in storage/)
    end
  end
end
