require "rails_helper"

RSpec.describe "Workspace Settings", type: :request do
  describe "unauthenticated access" do
    it "redirects GET /workspaces/:slug/settings/edit to sign in" do
      get edit_workspace_settings_path(workspace_slug: "any-slug")
      expect(response).to redirect_to(new_session_path)
    end
  end

  context "authenticated" do
    describe "GET /workspaces/:workspace_slug/settings/edit" do
      it "renders the settings form" do
        workspace = create(:workspace)
        sign_in_as_owner_of(workspace)
        get edit_workspace_settings_path(workspace)
        expect(response).to have_http_status(:ok)
      end
    end

    describe "PATCH /workspaces/:workspace_slug/settings" do
      it "updates max_members" do
        workspace = create(:workspace)
        sign_in_as_owner_of(workspace)
        patch workspace_settings_path(workspace), params: { workspace: { max_members: 10 } }
        expect(workspace.reload.max_members).to eq(10)
      end

      it "updates max_projects" do
        workspace = create(:workspace)
        sign_in_as_owner_of(workspace)
        patch workspace_settings_path(workspace), params: { workspace: { max_projects: 5 } }
        expect(workspace.reload.max_projects).to eq(5)
      end

      it "redirects with success message" do
        workspace = create(:workspace)
        sign_in_as_owner_of(workspace)
        patch workspace_settings_path(workspace), params: { workspace: { max_members: 10 } }
        expect(response).to redirect_to(edit_workspace_settings_path(workspace))
        expect(flash[:notice]).to eq(I18n.t("workspaces.settings.update.success"))
      end
    end

    describe "PATCH file limits" do
      it "stores a size entered in megabytes as bytes" do
        workspace = create(:workspace)
        sign_in_as_owner_of(workspace)
        patch workspace_settings_path(workspace), params: { workspace: { file_limits: { pdf: { size_mb: "2" } } } }
        expect(workspace.reload.file_limits).to eq({ "pdf" => { "size" => 2 * 1024 * 1024 } })
      end

      it "stores a fractional megabyte size as whole bytes" do
        workspace = create(:workspace)
        sign_in_as_owner_of(workspace)
        patch workspace_settings_path(workspace), params: { workspace: { file_limits: { svg: { size_mb: "0.5" } } } }
        expect(workspace.reload.file_limits).to eq({ "svg" => { "size" => 524_288 } })
      end

      it "turns a file type off and back on" do
        workspace = create(:workspace)
        sign_in_as_owner_of(workspace)
        patch workspace_settings_path(workspace), params: { workspace: { file_limits: { svg: { enabled: "0" } } } }
        expect(workspace.reload.file_limits).to eq({ "svg" => { "enabled" => false } })
        patch workspace_settings_path(workspace), params: { workspace: { file_limits: { svg: { enabled: "1" } } } }
        expect(workspace.reload.file_limits).to eq({})
      end

      it "removes a limit whose field is left empty, keeping the limits the form does not carry" do
        workspace = create(:workspace, file_limits: { "pdf" => { "size" => 2.megabytes }, "image" => { "pixels" => 1000 } })
        sign_in_as_owner_of(workspace)
        patch workspace_settings_path(workspace), params: { workspace: { file_limits: { pdf: { size_mb: "" } } } }
        expect(workspace.reload.file_limits).to eq({ "image" => { "pixels" => 1000 } })
      end

      it "refuses a size above the app's limit with the message, keeping what was typed" do
        workspace = create(:workspace)
        sign_in_as_owner_of(workspace)
        ceiling = StoredFiles.config.pdf[:size]
        typed = (ceiling / 1.megabyte + 1).to_s
        patch workspace_settings_path(workspace), params: { workspace: { file_limits: { pdf: { size_mb: typed } } } }
        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.body).to include(I18n.t("stored_files.limits.errors.above_ceiling", file_type: "PDFs",
                                                                                            max: ActiveSupport::NumberHelper.number_to_human_size(ceiling)))
        pdf_size = Nokogiri::HTML(response.body).at_css("input[name='workspace[file_limits][pdf][size_mb]']")
        expect(pdf_size["value"]).to eq(typed)
        expect(pdf_size["aria-invalid"]).to eq("true")
        expect(Nokogiri::HTML(response.body).at_css("[data-slot='error-summary'] a")["href"]).to eq("##{pdf_size["id"]}")
        expect(workspace.reload.file_limits).to eq({})
      end

      [ "lots", "1e5000000", "-1", "+3", "0,5", "2MB", "1_000", ".5", "1e3" ].each do |text|
        it "refuses #{text.inspect} as a size, answering the form and storing nothing" do
          workspace = create(:workspace)
          sign_in_as_owner_of(workspace)
          patch workspace_settings_path(workspace), params: { workspace: { file_limits: { pdf: { size_mb: text } } } }
          expect(response).to have_http_status(:unprocessable_entity)
          expect(response.body.bytesize).to be < 200_000
          expect(Nokogiri::HTML(response.body).at_css("input[name='workspace[file_limits][pdf][size_mb]']")["value"]).to eq(text)
          expect(workspace.reload.file_limits).to eq({})
        end
      end

      it "refuses a size that rounds to no bytes" do
        workspace = create(:workspace)
        sign_in_as_owner_of(workspace)
        patch workspace_settings_path(workspace), params: { workspace: { file_limits: { pdf: { size_mb: "0.0000001" } } } }
        expect(response).to have_http_status(:unprocessable_entity)
        expect(workspace.reload.file_limits).to eq({})
      end

      it "reads a size with spaces around it" do
        workspace = create(:workspace)
        sign_in_as_owner_of(workspace)
        patch workspace_settings_path(workspace), params: { workspace: { file_limits: { pdf: { size_mb: " 2 " } } } }
        expect(workspace.reload.file_limits).to eq({ "pdf" => { "size" => 2.megabytes } })
      end

      [ "text", [ "text" ] ].each do |value|
        it "answers the form, not an error page, when file_limits is #{value.class.name.downcase}" do
          workspace = create(:workspace)
          sign_in_as_owner_of(workspace)
          patch workspace_settings_path(workspace), params: { workspace: { file_limits: value } }
          expect(response).to have_http_status(:unprocessable_entity)
          expect(response.body).to include("File limits must be set per file type.")
          expect(workspace.reload.file_limits).to eq({})
        end
      end

      it "keeps an image's pixel and side limits when the form saves only its size" do
        workspace = create(:workspace, file_limits: { "image" => { "pixels" => 1000, "longest_side" => 500 } })
        sign_in_as_owner_of(workspace)
        patch workspace_settings_path(workspace), params: { workspace: { file_limits: { image: { enabled: "1", size_mb: "2" } } } }
        expect(workspace.reload.file_limits).to eq({ "image" => { "pixels" => 1000, "longest_side" => 500, "size" => 2.megabytes } })
      end

      it "lets an admin save limits" do
        workspace = create(:workspace)
        admin = create(:user)
        create(:membership, :admin, user: admin, workspace: workspace)
        sign_in(admin)
        patch workspace_settings_path(workspace), params: { workspace: { file_limits: { pdf: { size_mb: "2" } } } }
        expect(workspace.reload.file_limits).to eq({ "pdf" => { "size" => 2.megabytes } })
      end

      it "refuses a plain member, leaving the limits alone" do
        workspace = create(:workspace)
        member = create(:user)
        create(:membership, user: member, workspace: workspace)
        sign_in(member)
        patch workspace_settings_path(workspace), params: { workspace: { file_limits: { pdf: { size_mb: "2" } } } }
        expect(response).to redirect_to(workspace_path(workspace))
        expect(workspace.reload.file_limits).to eq({})
      end

      it "refuses a member who may not manage settings, leaving the limits alone" do
        workspace = create(:workspace)
        viewer = create(:user)
        create(:membership, :viewer, user: viewer, workspace: workspace)
        sign_in(viewer)
        patch workspace_settings_path(workspace), params: { workspace: { file_limits: { pdf: { size_mb: "2" } } } }
        expect(response).to redirect_to(workspace_path(workspace))
        expect(workspace.reload.file_limits).to eq({})
      end

      it "shows each file type with the app's limit beside the field" do
        workspace = create(:workspace, file_limits: { "pdf" => { "size" => 2.megabytes } })
        sign_in_as_owner_of(workspace)
        get edit_workspace_settings_path(workspace)
        hint = I18n.t("stored_files.limits.form.size_hint", max: ActiveSupport::NumberHelper.number_to_human_size(StoredFiles.config.pdf[:size]))
        expect(response.body).to include(ERB::Util.html_escape(hint))
        expect(Nokogiri::HTML(response.body).at_css("input[name='workspace[file_limits][pdf][size_mb]']")["value"]).to eq("2")
      end
    end

    describe "file types the app turned off" do
      it "leaves a file type the app turned off out of the form, keeping the workspace's limits for it" do
        allow(StoredFiles).to receive(:config).and_return(StoredFiles.config.deep_dup.tap { it.video.enabled = false })
        workspace = create(:workspace, file_limits: { "video" => { "size" => 5.megabytes } })
        sign_in_as_owner_of(workspace)
        get edit_workspace_settings_path(workspace)
        page = Nokogiri::HTML(response.body)
        expect(page.at_css("input[name='workspace[file_limits][video][size_mb]']")).to be_nil
        expect(page.at_css("input[name='workspace[file_limits][pdf][size_mb]']")).to be_present
        patch workspace_settings_path(workspace), params: { workspace: { file_limits: { pdf: { size_mb: "2" } } } }
        expect(workspace.reload.file_limits).to eq({ "video" => { "size" => 5.megabytes }, "pdf" => { "size" => 2.megabytes } })
      end

      it "lets an admin turn captions off and lower their size" do
        workspace = create(:workspace)
        sign_in_as_owner_of(workspace)

        get edit_workspace_settings_path(workspace)

        page = Nokogiri::HTML(response.body)
        expect(page.at_css("input[name='workspace[file_limits][caption][size_mb]']")).to be_present
        expect(page.at_css("input[type='checkbox'][name='workspace[file_limits][caption][enabled]']")).to be_present
      end

      it "lets an admin turn embeds off, which have no size to lower" do
        workspace = create(:workspace)
        sign_in_as_owner_of(workspace)

        get edit_workspace_settings_path(workspace)
        page = Nokogiri::HTML(response.body)
        patch workspace_settings_path(workspace), params: { workspace: { file_limits: { embed: { enabled: "0" } } } }

        expect(page.at_css("input[name='workspace[file_limits][embed][enabled]']")).to be_present
        expect(page.at_css("input[name='workspace[file_limits][embed][size_mb]']")).to be_nil
        expect(workspace.reload.file_limits).to eq("embed" => { "enabled" => false })
      end

      it "shows the file type once the app turns it on" do
        workspace = create(:workspace)
        sign_in_as_owner_of(workspace)
        video_on = StoredFiles.config.deep_dup.tap { it.video.enabled = true }
        allow(StoredFiles).to receive(:config).and_return(video_on)
        get edit_workspace_settings_path(workspace)
        expect(Nokogiri::HTML(response.body).at_css("input[name='workspace[file_limits][video][size_mb]']")).to be_present
      end
    end

    describe "PATCH with invalid params" do
      it "returns unprocessable entity for zero max_members" do
        workspace = create(:workspace)
        sign_in_as_owner_of(workspace)
        patch workspace_settings_path(workspace), params: { workspace: { max_members: 0 } }
        expect(response).to have_http_status(:unprocessable_entity)
      end
    end

    describe "authorization" do
      it "rejects non-owner/admin access" do
        workspace = create(:workspace)
        sign_in_as_owner_of(workspace)
        viewer = create(:user)
        create(:membership, :viewer, user: viewer, workspace: workspace)
        sign_in(viewer)
        get edit_workspace_settings_path(workspace)
        expect(response).to redirect_to(workspace_path(workspace))
      end
    end
  end
end
