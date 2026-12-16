require "rails_helper"

RSpec.describe "Identity#apply" do
  include ActiveJob::TestHelper
  include StoredFileFixtures

  def avatar_upload = fixture_file_upload("avatar.png", "image/png")
  def served_path_of(stored_file) = Rails.application.routes.url_helpers.stored_file_path(stored_file.signed_id(purpose: :stored_file))
  def gps_upload = fixture_file_upload("stored_files/gps.jpg", "image/jpeg")
  def pdf_named_as_png = fixture_file_upload("stored_files/sample.pdf", "image/png")
  def svg_named_as_png = Rack::Test::UploadedFile.new(StringIO.new(%(<svg xmlns="http://www.w3.org/2000/svg"><rect width="1" height="1"/></svg>)), "image/png", original_filename: "picture.png")
  def svg_declared_as_svg = Rack::Test::UploadedFile.new(StringIO.new(%(<svg xmlns="http://www.w3.org/2000/svg"><rect width="1" height="1"/></svg>)), "image/svg+xml", original_filename: "picture.svg")

  describe UserIdentity do
    describe "source guard" do
      it "fails with :source_unavailable and no side effects for an unavailable source" do
        user = create(:user)

        result = user.identity.apply(source: "gravatar") # no gravatar on a fresh user

        expect(result).not_to be_success
        expect(result.error).to eq(:source_unavailable)
        expect(user.reload.avatar_source).to eq("initials")
      end

      it "fails when a file is sent but upload is not an available source" do
        user = create(:user)
        allow(user).to receive(:available_avatar_sources).and_return(%w[gravatar initials])

        result = user.identity.apply(image: avatar_upload)

        expect(result.error).to eq(:source_unavailable)
        expect(user.reload.avatar).not_to be_attached
      end

      it "lets a file upload win over a stale unavailable source param (upload-wins)" do
        user = create(:user)

        result = user.identity.apply(image: avatar_upload, source: "gravatar")

        expect(result).to be_success
        user.reload
        expect(user.avatar).to be_attached
        expect(user.avatar_source).to eq("upload")
      end
    end

    describe "attach beats" do
      it "assigns the image and sets source to upload in one save" do
        user = create(:user)

        result = user.identity.apply(image: avatar_upload, image_original: avatar_upload)

        expect(result).to be_success
        user.reload
        expect(user.avatar).to be_attached
        expect(user.avatar_source).to eq("upload")
      end
    end

    describe "the original" do
      it "keeps a new original only as a stored file the user holds and uploaded, waiting for its job" do
        create(:user)
        user = create(:user)

        user.identity.apply(image: avatar_upload, image_original: avatar_upload)

        stored_file = StoredFile.find_by!(holder: user)
        expect(user.reload.avatar_original).not_to be_attached
        expect([ stored_file.uploader, stored_file.kind, stored_file.state ]).to eq([ user, "image", "processing" ])
        expect(stored_file).to be_upload_sealed
        expect(stored_file.opened_upload.read).to eq(file_fixture("avatar.png").binread)
        expect(StoredFile::ProcessJob).to have_been_enqueued.with(stored_file, stored_file.revision)
      end

      it "stores the original sealed, and no file in storage holds its bytes" do
        user = create(:user)

        with_own_storage do |root|
          user.identity.apply(image: avatar_upload, image_original: gps_upload)

          expect(files_under(root).size).to eq(2)
          expect(files_holding(fixture_bytes("gps.jpg"), root)).to be_empty
          expect(files_holding(file_fixture("avatar.png").binread, root).size).to eq(1)
        end
      end

      it "refuses an original that is not an uploaded file, writing nothing" do
        user = create(:user)
        blobs = ActiveStorage::Blob.count

        result = user.identity.apply(image: avatar_upload, image_original: "not a file")

        expect(result.error).to eq(:invalid)
        expect(result.error_message).to eq(ActiveModel::Error.new(user, :avatar_original, :invalid).full_message)
        expect([ StoredFile.where(holder: user).count, ActiveStorage::Blob.count ]).to eq([ 0, blobs ])
        expect(user.reload.avatar).not_to be_attached
      end

      it "refuses an original past the avatar's stored file limit before writing any blob" do
        user = create(:user)
        allow(user).to receive(:stored_file_limits).and_return(image: { size: 500 })
        blobs = ActiveStorage::Blob.count

        result = user.identity.apply(image: avatar_upload, image_original: avatar_upload)

        expect(result.error).to eq(:invalid)
        expect(result.error_message).to eq(ActiveModel::Error.new(user, :avatar_original, :less_than_or_equal_to, count: "500 Bytes").full_message)
        expect([ StoredFile.where(holder: user).count, ActiveStorage::Blob.count ]).to eq([ 0, blobs ])
      end

      it "refuses a PDF, an SVG named as an image or an SVG declared as one before writing anything, keeping the earlier original" do
        user = create(:user)
        user.identity.apply(image: avatar_upload, image_original: avatar_upload)
        earlier = StoredFile.find_by!(holder: user)
        blobs = ActiveStorage::Blob.count

        results = [ pdf_named_as_png, svg_named_as_png, svg_declared_as_svg ].map { |upload| user.identity.apply(image: avatar_upload, image_original: upload) }

        expect(results.map(&:error)).to eq([ :invalid, :invalid, :invalid ])
        expect(results.map(&:error_message)).to all(eq(ActiveModel::Error.new(user, :avatar_original, :invalid).full_message))
        expect(StoredFile.where(holder: user)).to eq([ earlier ])
        expect(ActiveStorage::Blob.count).to eq(blobs)
      end

      it "keeps an original exactly at the limit" do
        user = create(:user)
        allow(user).to receive(:stored_file_limits).and_return(image: { size: 803 })

        result = user.identity.apply(image: avatar_upload, image_original: avatar_upload)

        expect(result).to be_success
      end

      it "never analyzes the raw original in the app" do
        user = create(:user)

        user.identity.apply(image: avatar_upload, image_original: avatar_upload)

        expect(ActiveStorage::AnalyzeJob).not_to have_been_enqueued.with(StoredFile.find_by!(holder: user).upload.blob)
      end

      it "is cleaned and sealed by the job like any image" do
        user = create(:user)
        user.identity.apply(image: avatar_upload, image_original: avatar_upload)

        perform_enqueued_jobs(only: StoredFile::ProcessJob)

        stored_file = StoredFile.find_by!(holder: user)
        expect(stored_file.state).to eq("ready")
        expect([ stored_file.file, stored_file.original ]).to all(be_attached)
        expect(stored_file.upload).not_to be_attached
      end

      it "releases the user's earlier original when a new one arrives" do
        user = create(:user)
        user.identity.apply(image: avatar_upload, image_original: avatar_upload)
        earlier = StoredFile.find_by!(holder: user)

        user.identity.apply(image: avatar_upload, image_original: avatar_upload)

        expect(StoredFile.exists?(earlier.id)).to be(false)
        expect(StoredFile.where(holder: user).count).to eq(1)
      end

      it "purges an original kept from before stored files when a new one arrives" do
        user = create(:user, :with_avatar)

        user.identity.apply(image: avatar_upload, image_original: avatar_upload)

        expect(user.reload.avatar_original).not_to be_attached
      end

      it "stores nothing when the original is not an image" do
        user = create(:user)
        text = fixture_file_upload("avatar.png", "text/plain")
        blobs = ActiveStorage::Blob.count

        result = user.identity.apply(image: avatar_upload, image_original: text)

        expect(result.error).to eq(:invalid)
        expect(StoredFile.where(holder: user)).to be_empty
        expect(ActiveStorage::Blob.count).to eq(blobs)
        expect(user.reload.avatar).not_to be_attached
      end
    end

    describe "the cropper's address" do
      it "is the cleaned file through the files route once the original is ready" do
        user = create(:user)
        user.identity.apply(image: avatar_upload, image_original: avatar_upload)
        perform_enqueued_jobs(only: StoredFile::ProcessJob)

        url = user.reload.identity.cropper_url { raise "a stored original never goes through an attachment url" }

        expect(url).to start_with("/files/")
        expect(StoredFile.find_signed(url.delete_prefix("/files/"), purpose: :stored_file)).to eq(StoredFile.find_by!(holder: user))
      end

      it "is the current picture while the original is still processing" do
        user = create(:user)
        user.identity.apply(image: avatar_upload, image_original: avatar_upload)

        loaded = user.reload.identity.cropper_url { |attachment| attachment }

        expect(loaded).to eq(user.avatar)
      end

      it "is an original from before stored files, until it is re-homed" do
        user = create(:user, :with_avatar)

        loaded = user.identity.cropper_url { |attachment| attachment }

        expect(loaded).to eq(user.avatar_original)
      end
    end

    describe "crop metadata" do
      it "keeps the coordinates in the new original's edits" do
        user = create(:user)

        user.identity.apply(image: avatar_upload, image_original: avatar_upload, crop_coordinates: '{"x":1,"y":2,"w":3,"h":4}')

        expect(StoredFile.find_by!(holder: user).edits).to eq("crop" => { "x" => 1, "y" => 2, "w" => 3, "h" => 4 })
      end

      it "updates the stored original's edits on a re-crop (no new original sent)" do
        user = create(:user)
        user.identity.apply(image: avatar_upload, image_original: avatar_upload)

        result = user.identity.apply(image: avatar_upload, crop_coordinates: '{"x":5,"y":6,"w":7,"h":8}')

        expect(result).to be_success
        expect(StoredFile.find_by!(holder: user).edits).to eq("crop" => { "x" => 5, "y" => 6, "w" => 7, "h" => 8 })
      end

      it "updates an original from before stored files on a re-crop" do
        user = create(:user, :with_avatar)

        result = user.identity.apply(image: avatar_upload, crop_coordinates: '{"x":5,"y":6,"w":7,"h":8}')

        expect(result).to be_success
        expect(user.reload.avatar_original.blob.metadata["crop"])
          .to eq("x" => 5, "y" => 6, "w" => 7, "h" => 8)
      end

      it "ignores malformed JSON without failing" do
        user = create(:user)

        result = user.identity.apply(image: avatar_upload, image_original: avatar_upload, crop_coordinates: "not-json{")

        expect(result).to be_success
        expect(StoredFile.find_by!(holder: user).edits).to eq({})
      end

      it "ignores coordinates missing required keys" do
        user = create(:user)

        result = user.identity.apply(image: avatar_upload, image_original: avatar_upload, crop_coordinates: '{"foo":1}')

        expect(result).to be_success
        expect(StoredFile.find_by!(holder: user).edits).to eq({})
      end

      it "ignores non-numeric coordinate values" do
        user = create(:user)

        result = user.identity.apply(image: avatar_upload, image_original: avatar_upload,
                                     crop_coordinates: '{"x":"a","y":"b","w":"c","h":"d"}')

        expect(result).to be_success
        expect(StoredFile.find_by!(holder: user).edits).to eq({})
      end

      it "ignores coordinates when no original is in play" do
        user = create(:user)

        result = user.identity.apply(source: "initials", crop_coordinates: '{"x":1,"y":2,"w":3,"h":4}')

        expect(result).to be_success
      end
    end

    describe "source switch" do
      it "releases the stored original when the resulting source is not upload" do
        user = create(:user)
        user.identity.apply(image: avatar_upload, image_original: avatar_upload)

        result = user.identity.apply(source: "initials")

        expect(result).to be_success
        expect(StoredFile.where(holder: user)).to be_empty
      end

      it "purges both attachments when the resulting source is not upload — regardless of prior source" do
        user = create(:user, :with_avatar)
        user.update_columns(avatar_source: "gravatar") # prior source is NOT upload

        result = user.identity.apply(source: "initials")

        expect(result).to be_success
        user.reload
        expect(user.avatar).not_to be_attached
        expect(user.avatar_original).not_to be_attached
        expect(user.avatar_source).to eq("initials")
      end

      it "keeps both attachments and their files when the save fails" do
        user = create(:user, :with_avatar)
        user.update_columns(primary_color: 999)
        keys = [ user.avatar.blob.key, user.avatar_original.blob.key ]

        result = user.identity.apply(source: "initials")

        expect(result).not_to be_success
        user.reload
        expect(user.avatar).to be_attached
        expect(user.avatar_original).to be_attached
        expect(user.avatar_source).to eq("upload")
        expect(keys.map { |key| ActiveStorage::Blob.service.exist?(key) }).to eq([ true, true ])
      end

      it "does not purge when switching TO upload" do
        user = create(:user, :with_avatar)

        result = user.identity.apply(source: "upload")

        expect(result).to be_success
        expect(user.reload.avatar).to be_attached
      end
    end

    describe "color and blank handling" do
      it "assigns primary_color from a string" do
        user = create(:user)

        result = user.identity.apply(source: "initials", color: "270")

        expect(result).to be_success
        expect(user.reload.primary_color).to eq(270)
      end

      it "treats blank source and color as absent" do
        user = create(:user)

        result = user.identity.apply(source: "", color: "")

        expect(result).to be_success
        expect(user.reload.avatar_source).to eq("initials")
      end
    end

    describe "failure" do
      it "returns :invalid with the errors sentence and persists nothing" do
        user = create(:user)

        result = user.identity.apply(image: avatar_upload, image_original: avatar_upload, color: "999")

        expect(result).not_to be_success
        expect(result.error).to eq(:invalid)
        expect(result.error_message).to be_present
        user.reload
        expect(user.avatar).not_to be_attached
        expect(user.avatar_original).not_to be_attached
        expect(StoredFile.where(holder: user)).to be_empty
        expect(user.primary_color).not_to eq(999)
      end

      it "keeps no row, blob or stored bytes of a new original, and the earlier original, when the model's save fails" do
        user = create(:user)
        user.identity.apply(image: avatar_upload, image_original: avatar_upload)
        earlier = StoredFile.find_by!(holder: user)
        blobs = ActiveStorage::Blob.ids.sort

        with_own_storage do |root|
          perform_enqueued_jobs(except: StoredFile::ProcessJob) { user.identity.apply(image: avatar_upload, image_original: gps_upload, color: "999") }

          expect(files_under(root)).to be_empty
        end
        expect(StoredFile.where(holder: user)).to eq([ earlier ])
        expect(ActiveStorage::Blob.ids.sort).to eq(blobs)
        expect(earlier.reload.opened_upload.read).to eq(file_fixture("avatar.png").binread)
      end

      it "keeps the earlier original, which the cropper still loads, and no row of the new one, when storage refuses the sealed bytes" do
        user = create(:user)
        user.identity.apply(image: avatar_upload, image_original: avatar_upload)
        perform_enqueued_jobs(only: StoredFile::ProcessJob)
        earlier = StoredFile.find_by!(holder: user)
        refuse_sealed_bytes

        perform_enqueued_jobs(except: StoredFile::ProcessJob) do
          expect { user.identity.apply(image: avatar_upload, image_original: gps_upload) }.to raise_error(Errno::ENOSPC)
        end

        expect(StoredFile.where(holder: user)).to eq([ earlier ])
        expect(earlier.opened_original.read).to eq(file_fixture("avatar.png").binread)
        expect(user.reload.identity.cropper_url { raise "not the stored original" }).to eq(served_path_of(earlier))
        expect(StoredFile::ProcessJob).not_to have_been_enqueued
      end

      it "keeps an original from before stored files, and its bytes, when storage refuses the sealed bytes" do
        user = create(:user, :with_avatar)
        legacy = user.avatar_original.blob
        refuse_sealed_bytes

        perform_enqueued_jobs(except: StoredFile::ProcessJob) do
          expect { user.identity.apply(image: avatar_upload, image_original: gps_upload) }.to raise_error(Errno::ENOSPC)
        end

        expect(user.reload.avatar_original.blob).to eq(legacy)
        expect(legacy.service.exist?(legacy.key)).to be(true)
        expect(StoredFile.where(holder: user)).to be_empty
      end

      it "takes another original after storage refused one" do
        user = create(:user)
        user.identity.apply(image: avatar_upload, image_original: avatar_upload)
        refuse_sealed_bytes
        expect { user.identity.apply(image: avatar_upload, image_original: gps_upload) }.to raise_error(Errno::ENOSPC)
        accept_sealed_bytes

        result = user.reload.identity.apply(image: avatar_upload, image_original: gps_upload)

        expect(result).to be_success
        expect(StoredFile.where(holder: user).sole.opened_upload.read).to eq(fixture_bytes("gps.jpg"))
      end

      it "raises storage's refusal, and reports the other error, when the refused original can't be released either" do
        user = create(:user)
        stuck = IOError.new("queue away")
        refuse_sealed_bytes
        allow(ActiveStorage::PurgeJob).to receive(:perform_later).and_raise(stuck)
        allow(Rails.error).to receive(:report).and_call_original

        expect { user.identity.apply(image: avatar_upload, image_original: gps_upload) }.to raise_error(Errno::ENOSPC)

        expect(Rails.error).to have_received(:report).with(stuck, hash_including(handled: true))
      end

      describe "inside a transaction of the caller's own" do
        it "keeps an original from before stored files, and its bytes, when that transaction rolls back" do
          user = create(:user, :with_avatar)
          legacy = user.avatar_original.blob

          perform_enqueued_jobs(except: StoredFile::ProcessJob) do
            User.transaction do
              user.identity.apply(image: avatar_upload, image_original: gps_upload)
              raise ActiveRecord::Rollback
            end
          end

          expect(user.reload.avatar_original.blob).to eq(legacy)
          expect(legacy.service.exist?(legacy.key)).to be(true)
          expect(StoredFile.where(holder: user)).to be_empty
        end

        it "keeps the picture and its original when a switch to initials rolls back" do
          user = create(:user, :with_avatar)
          keys = [ user.avatar.blob.key, user.avatar_original.blob.key ]

          User.transaction do
            user.identity.apply(source: "initials")
            raise ActiveRecord::Rollback
          end

          expect(user.reload.avatar).to be_attached
          expect(keys.map { |key| ActiveStorage::Blob.service.exist?(key) }).to eq([ true, true ])
        end

        it "keeps a picture and original uploaded after a switch to initials, and none from before it" do
          user = create(:user, :with_avatar)
          user.identity.apply(image: avatar_upload, image_original: avatar_upload)

          User.transaction do
            user.identity.apply(source: "initials")
            user.identity.apply(image: avatar_upload, image_original: gps_upload)
          end

          expect(user.reload).to have_attributes(avatar_source: "upload", avatar: be_attached)
          expect(user.avatar.service.exist?(user.avatar.key)).to be(true)
          expect(StoredFile.where(holder: user).sole.opened_upload.read).to eq(fixture_bytes("gps.jpg"))
        end

        it "keeps a picture and original another instance uploads after a switch to initials" do
          user = create(:user, :with_avatar)

          User.transaction do
            user.identity.apply(source: "initials")
            User.find(user.id).identity.apply(image: avatar_upload, image_original: gps_upload)
          end

          expect(user.reload).to have_attributes(avatar_source: "upload", avatar: be_attached)
          expect(StoredFile.where(holder: user).sole.opened_upload.read).to eq(fixture_bytes("gps.jpg"))
        end

        %w[initials gravatar].each do |source|
          it "keeps no picture or original uploaded before a switch to #{source}" do
            user = create(:user, has_gravatar: true)

            User.transaction do
              user.identity.apply(image: avatar_upload, image_original: gps_upload)
              user.identity.apply(source:)
            end

            expect(user.reload.avatar_source).to eq(source)
            expect(user.avatar).not_to be_attached
            expect(StoredFile.where(holder: user)).to be_empty
          end
        end

        it "drops the original from before a switch to initials when only a picture is uploaded after it" do
          user = create(:user)
          user.identity.apply(image: avatar_upload, image_original: avatar_upload)

          User.transaction do
            user.identity.apply(source: "initials")
            user.identity.apply(image: avatar_upload)
          end

          expect(user.reload.avatar).to be_attached
          expect(StoredFile.where(holder: user)).to be_empty
        end

        it "still purges the picture from before a switch to initials when a later upload is refused" do
          user = create(:user, :with_avatar)
          user.identity.apply(image: avatar_upload, image_original: avatar_upload)

          User.transaction do
            user.identity.apply(source: "initials")
            user.identity.apply(image: avatar_upload, image_original: gps_upload, color: "999")
          end

          expect(user.reload.avatar_source).to eq("initials")
          expect(user.avatar).not_to be_attached
          expect(StoredFile.where(holder: user)).to be_empty
        end

        it "keeps the earlier original alone when storage refuses the new one as that transaction commits" do
          user = create(:user)
          user.identity.apply(image: avatar_upload, image_original: avatar_upload)
          earlier = StoredFile.find_by!(holder: user)
          refuse_sealed_bytes

          expect { User.transaction { user.identity.apply(image: avatar_upload, image_original: gps_upload) } }.to raise_error(Errno::ENOSPC)

          expect(StoredFile.where(holder: user)).to eq([ earlier ])
        end

        it "releases the earlier original once that transaction commits" do
          user = create(:user, :with_avatar)
          user.identity.apply(image: avatar_upload, image_original: avatar_upload)

          User.transaction { user.identity.apply(image: avatar_upload, image_original: gps_upload) }

          expect(StoredFile.where(holder: user).sole.opened_upload.read).to eq(fixture_bytes("gps.jpg"))
          expect(user.reload.avatar_original).not_to be_attached
        end

        it "keeps no new original when the model's save fails and that transaction commits" do
          user = create(:user)

          result = User.transaction { user.identity.apply(image: avatar_upload, image_original: gps_upload, color: "999") }

          expect(result).not_to be_success
          expect(StoredFile.where(holder: user)).to be_empty
        end
      end

      it "leaves a prior avatar intact when a replacement fails (single-save semantics)" do
        user = create(:user, :with_avatar)
        old_blob_id = user.avatar.blob.id

        result = user.identity.apply(image: avatar_upload, color: "999")

        expect(result).not_to be_success
        user.reload
        expect(user.avatar).to be_attached
        expect(user.avatar.blob.id).to eq(old_blob_id)
      end
    end

    describe "name" do
      it "raises for a user identity — name is workspace-only" do
        user = create(:user)

        expect { user.identity.apply(name: "x") }.to raise_error(ArgumentError, /name is not part of/)
      end
    end
  end

  describe WorkspaceIdentity do
    it "maps the write flow onto logo attributes" do
      workspace = create(:workspace)

      result = WorkspaceIdentity.new(workspace, by: create(:user)).apply(image: avatar_upload, image_original: avatar_upload)

      expect(result).to be_success
      workspace.reload
      expect(workspace.logo).to be_attached
      expect(workspace.logo_source).to eq("upload")
    end

    describe "the original" do
      it "keeps a new original only as a stored file the workspace holds, uploaded by the admin saving it" do
        workspace = create(:workspace)
        admin = create(:user)

        WorkspaceIdentity.new(workspace, by: admin).apply(image: avatar_upload, image_original: avatar_upload,
                                                          crop_coordinates: '{"x":1,"y":2,"w":3,"h":4}')

        stored_file = StoredFile.find_by!(holder: workspace)
        expect(workspace.reload.logo_original).not_to be_attached
        expect([ stored_file.uploader, stored_file.workspace, stored_file.kind, stored_file.state ]).to eq([ admin, workspace, "image", "processing" ])
        expect(stored_file).to be_upload_sealed
        expect(stored_file.opened_upload.read).to eq(file_fixture("avatar.png").binread)
        expect(stored_file.edits).to eq("crop" => { "x" => 1, "y" => 2, "w" => 3, "h" => 4 })
        expect(StoredFile::ProcessJob).to have_been_enqueued.with(stored_file, stored_file.revision)
      end

      it "is stored sealed, and no file in storage holds its bytes" do
        workspace = create(:workspace)
        admin = create(:user)

        with_own_storage do |root|
          WorkspaceIdentity.new(workspace, by: admin).apply(image: avatar_upload, image_original: gps_upload)

          expect(files_under(root).size).to eq(2)
          expect(files_holding(fixture_bytes("gps.jpg"), root)).to be_empty
        end
      end

      it "is cleaned and sealed by the job, leaving no upload and no logo_original attachment" do
        workspace = create(:workspace)
        WorkspaceIdentity.new(workspace, by: create(:user)).apply(image: avatar_upload, image_original: avatar_upload)

        perform_enqueued_jobs(only: StoredFile::ProcessJob)

        stored_file = StoredFile.find_by!(holder: workspace)
        expect(stored_file.state).to eq("ready")
        expect([ stored_file.file, stored_file.original ]).to all(be_attached)
        expect(stored_file.upload).not_to be_attached
        expect(workspace.reload.logo_original).not_to be_attached
      end

      it "raises before writing anything when no one is named as its uploader" do
        workspace = create(:workspace)
        blobs = ActiveStorage::Blob.count

        expect { workspace.identity.apply(image: avatar_upload, image_original: avatar_upload) }.to raise_error(ArgumentError, /uploader/)
        expect([ StoredFile.where(holder: workspace).count, ActiveStorage::Blob.count ]).to eq([ 0, blobs ])
      end

      it "refuses an original that is not an uploaded file, writing nothing" do
        workspace = create(:workspace)
        blobs = ActiveStorage::Blob.count

        result = WorkspaceIdentity.new(workspace, by: create(:user)).apply(image: avatar_upload, image_original: { "not" => "a file" })

        expect(result.error).to eq(:invalid)
        expect(result.error_message).to eq(ActiveModel::Error.new(workspace, :logo_original, :invalid).full_message)
        expect([ StoredFile.where(holder: workspace).count, ActiveStorage::Blob.count ]).to eq([ 0, blobs ])
        expect(workspace.reload.logo).not_to be_attached
      end

      it "refuses a PDF, an SVG named as an image or an SVG declared as one before writing anything, keeping the earlier logo original" do
        workspace = create(:workspace)
        WorkspaceIdentity.new(workspace, by: create(:user)).apply(image: avatar_upload, image_original: avatar_upload)
        earlier = StoredFile.find_by!(holder: workspace)
        blobs = ActiveStorage::Blob.count

        results = [ pdf_named_as_png, svg_named_as_png, svg_declared_as_svg ].map do |upload|
          WorkspaceIdentity.new(workspace, by: create(:user)).apply(image: avatar_upload, image_original: upload)
        end

        expect(results.map(&:error)).to eq([ :invalid, :invalid, :invalid ])
        expect(results.map(&:error_message)).to all(eq(ActiveModel::Error.new(workspace, :logo_original, :invalid).full_message))
        expect(StoredFile.where(holder: workspace)).to eq([ earlier ])
        expect(ActiveStorage::Blob.count).to eq(blobs)
      end

      it "refuses an original past the logo's stored file limit before writing any blob" do
        workspace = create(:workspace)
        allow(workspace).to receive(:stored_file_limits).and_return(image: { size: 500 })
        blobs = ActiveStorage::Blob.count

        result = WorkspaceIdentity.new(workspace, by: create(:user)).apply(image: avatar_upload, image_original: avatar_upload)

        expect(result.error).to eq(:invalid)
        expect(result.error_message).to eq(ActiveModel::Error.new(workspace, :logo_original, :less_than_or_equal_to, count: "500 Bytes").full_message)
        expect([ StoredFile.where(holder: workspace).count, ActiveStorage::Blob.count ]).to eq([ 0, blobs ])
      end

      it "releases the workspace's earlier logo original when a new one arrives" do
        workspace = create(:workspace)
        WorkspaceIdentity.new(workspace, by: create(:user)).apply(image: avatar_upload, image_original: avatar_upload)
        earlier = StoredFile.find_by!(holder: workspace)

        WorkspaceIdentity.new(workspace, by: create(:user)).apply(image: avatar_upload, image_original: avatar_upload)

        expect(StoredFile.exists?(earlier.id)).to be(false)
        expect(StoredFile.where(holder: workspace).count).to eq(1)
      end

      it "purges a logo original kept from before stored files when a new one arrives" do
        workspace = create(:workspace, :with_logo)

        WorkspaceIdentity.new(workspace, by: create(:user)).apply(image: avatar_upload, image_original: avatar_upload)

        expect(workspace.reload.logo_original).not_to be_attached
      end

      it "updates the stored original's edits on a re-crop by another admin" do
        workspace = create(:workspace)
        WorkspaceIdentity.new(workspace, by: create(:user)).apply(image: avatar_upload, image_original: avatar_upload)

        result = WorkspaceIdentity.new(workspace, by: create(:user)).apply(image: avatar_upload, crop_coordinates: '{"x":5,"y":6,"w":7,"h":8}')

        expect(result).to be_success
        expect(StoredFile.find_by!(holder: workspace).edits).to eq("crop" => { "x" => 5, "y" => 6, "w" => 7, "h" => 8 })
      end

      it "releases the stored original when the logo goes back to initials" do
        workspace = create(:workspace)
        WorkspaceIdentity.new(workspace, by: create(:user)).apply(image: avatar_upload, image_original: avatar_upload)

        workspace.identity.apply(source: "initials")

        expect(StoredFile.where(holder: workspace)).to be_empty
      end
    end

    describe "the cropper's address" do
      it "is the cleaned file through the files route once the original is ready" do
        workspace = create(:workspace)
        WorkspaceIdentity.new(workspace, by: create(:user)).apply(image: avatar_upload, image_original: avatar_upload)
        perform_enqueued_jobs(only: StoredFile::ProcessJob)

        url = workspace.reload.identity.cropper_url { raise "a stored original never goes through an attachment url" }

        expect(url).to start_with("/files/")
        expect(StoredFile.find_signed(url.delete_prefix("/files/"), purpose: :stored_file)).to eq(StoredFile.find_by!(holder: workspace))
      end

      it "is the current logo while the original is still processing" do
        workspace = create(:workspace)
        WorkspaceIdentity.new(workspace, by: create(:user)).apply(image: avatar_upload, image_original: avatar_upload)

        loaded = workspace.reload.identity.cropper_url { |attachment| attachment }

        expect(loaded).to eq(workspace.logo)
      end

      it "is a logo original from before stored files, until it is re-homed" do
        workspace = create(:workspace, :with_logo)

        loaded = workspace.identity.cropper_url { |attachment| attachment }

        expect(loaded).to eq(workspace.logo_original)
      end
    end

    it "owns name: assigns it into the same save" do
      workspace = create(:workspace)

      result = workspace.identity.apply(source: "initials", color: "200", name: "Renamed Rockets")

      expect(result).to be_success
      workspace.reload
      expect(workspace.name).to eq("Renamed Rockets")
      expect(workspace.primary_color).to eq(200)
    end

    it "fails the whole apply when name is blank — nothing persists" do
      workspace = create(:workspace)

      result = workspace.identity.apply(image: avatar_upload, name: "")

      expect(result).not_to be_success
      expect(result.error).to eq(:invalid)
      workspace.reload
      expect(workspace.logo).not_to be_attached
      expect(workspace.name).to be_present
    end

    it "treats nil name as absent" do
      workspace = create(:workspace)

      result = workspace.identity.apply(source: "initials", name: nil)

      expect(result).to be_success
    end

    it "rejects gravatar as a source" do
      workspace = create(:workspace)

      result = workspace.identity.apply(source: "gravatar")

      expect(result.error).to eq(:source_unavailable)
    end
  end
end
