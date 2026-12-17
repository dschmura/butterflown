module Workspaces
  module Projects
    class ResourcesController < ApplicationController
      include WorkspaceScoped
      include ProjectScoped
      include EnforcesProjectTool
      enforces_tool :docs
      rate_limit to: 30, within: 3.minutes, only: [ :create, :update ],
        by: -> { Current.user&.id || request.remote_ip },
        with: -> {
          respond_to do |format|
            format.turbo_stream { render turbo_stream: error_toast(t("workspaces.projects.resources.rate_limited")), status: :too_many_requests }
            format.html { redirect_to workspace_project_resources_path(@workspace, @project), alert: t("workspaces.projects.resources.rate_limited") }
          end
        }
      before_action :set_resource, only: [ :show, :edit, :update, :destroy ]
      # The allowlist check is what makes the later constantize safe — declared
      # as a filter so an action can't forget it; it halts by redirecting.
      before_action :validate_resource_type, only: [ :new, :create ]

      def index
        authorize Resource
        @resources = @project.resources.kept.positioned.includes(:created_by)
      end

      def new
        authorize Resource
        @resource = @project.resources.build
        @resourceable = @type.constantize.new
      end

      def create
        authorize Resource

        @resourceable = @type.constantize.new
        ActiveRecord::Base.transaction do
          save_resourceable!(@resourceable)
          @resource = @project.resources.create!(
            resource_params.merge(resourceable: @resourceable, created_by: Current.user)
          )
        end
        redirect_to workspace_project_resource_path(@workspace, @project, @resource), notice: t(".success")
      rescue ActiveRecord::RecordInvalid => e
        if e.record.is_a?(Resource)
          @resource = e.record
        else
          # A refused resourceable keeps its errors and surfaces in the summary (#747).
          @resourceable = e.record
          @resource = @project.resources.build(resource_params)
          merge_errors(e.record)
        end
        restore_submitted_body(@resourceable)
        render :new, status: :unprocessable_entity
      end

      def show
        authorize @resource
      end

      def edit
        authorize @resource
        @resourceable = @resource.resourceable
      end

      def update
        authorize @resource
        ActiveRecord::Base.transaction do
          save_resourceable!(@resource.resourceable) if resourceable_params.present?
          @resource.update!(resource_params)
        end
        redirect_to workspace_project_resource_path(@workspace, @project, @resource), notice: t(".success")
      rescue ActiveRecord::RecordInvalid => e
        @resourceable = @resource.resourceable
        unless e.record.is_a?(Resource)
          @resource.assign_attributes(resource_params)
          merge_errors(e.record)
        end
        restore_submitted_body(@resourceable)
        render :edit, status: :unprocessable_entity
      end

      def destroy
        authorize @resource
        @resource.discard!
        redirect_to workspace_project_resources_path(@workspace, @project), notice: t(".success")
      end

      private

      # A Document is written through Document#write, which claims the stored files its body names (see /docs/developer/stored-files).
      def save_resourceable!(resourceable)
        return resourceable.update!(resourceable_params) unless resourceable.is_a?(Document)

        written = resourceable.write(resourceable_params[:body].to_s, by: Current.user, workspace: @workspace)
        raise ActiveRecord::RecordInvalid, written if written.errors.any?
      end

      def merge_errors(record)
        record.errors.each { |error| @resource.errors.add(:base, error.attribute == :body ? error.message : error.full_message) }
      end

      def restore_submitted_body(resourceable)
        resourceable.body = resourceable.without_pasted(resourceable_params[:body].to_s, by: Current.user) if resourceable.is_a?(Document) && resourceable_params.key?(:body)
      end

      def set_resource
        @resource = @project.resources.kept.find(params[:id])
      end

      def validate_resource_type
        type = params.dig(:resource, :type) || params[:type] || "Document"
        unless Resource::ALLOWED_RESOURCEABLE_TYPES.include?(type)
          return redirect_to workspace_project_resources_path(@workspace, @project),
            alert: t("workspaces.projects.resources.invalid_type")
        end
        @type = type
      end

      def resource_params
        permitted = [ :title, :status ]
        permitted << :shared_with_client if @project&.clientside_enabled?
        params.require(:resource).permit(*permitted)
      end

      def resourceable_params
        case @type || @resource&.resourceable_type
        when "Document"
          params.fetch(:document, {}).permit(:body)
        else
          {}
        end
      end
    end
  end
end
