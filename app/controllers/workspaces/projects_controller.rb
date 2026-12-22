module Workspaces
  class ProjectsController < ApplicationController
    include WorkspaceScoped
    include ProjectScoped
    # Collection actions carry no project slug to resolve.
    skip_before_action :set_project, only: [ :index, :new, :create ]
    helper_method :project_logo_src

    LOGO_SIZE = StoredFile::SIZES.first

    def index
      authorize Project
      # Not with_attached_logo, whose variant tree a logo attached before stored files never draws (#691).
      @projects = policy_scope(@workspace.projects).kept.not_archived.pinned_first_for(Current.user)
        .includes(:stored_files, logo_attachment: :blob)
      @archived_projects = policy_scope(@workspace.projects).kept.archived.order(:name)
    end

    def new
      authorize Project
      @project = @workspace.projects.build
    end

    def create
      authorize Project
      @project = @workspace.create_project(project_params, creator: Current.user)

      if @project.persisted?
        redirect_to workspace_project_path(@workspace, @project), notice: t(".success")
      else
        render :new, status: :unprocessable_entity
      end
    end

    def show
      authorize @project
      @activities = ActivityLog.for_project(@project).recent.for_feed
    end

    def edit
      authorize @project
    end

    def update
      authorize @project
      if @project.update(project_params)
        redirect_to workspace_project_path(@workspace, @project), notice: t(".success")
      else
        render :edit, status: :unprocessable_entity
      end
    end

    def destroy
      authorize @project
      @project.discard!
      redirect_to workspace_projects_path(@workspace), notice: t(".success")
    end

    private

    def project_params
      params.require(:project).permit(:name, :description)
    end

    # Both are read for every project, so the index's preloads of each are always used.
    def project_logo_src(project)
      stored, attached = project.logo_file, project.logo.blob
      if stored&.state == "ready" then stored_file_path(stored.signed_id(purpose: :stored_file), size: LOGO_SIZE)
      elsif attached then url_for(attached)
      end
    end
  end
end
