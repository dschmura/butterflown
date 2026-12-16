module Workspaces
  module Projects
    # Makes an embed of a link pasted in the editor; anything else answers 422, and the editor keeps its link.
    class EmbedsController < ApplicationController
      include WorkspaceScoped
      include ProjectScoped

      rate_limit to: StoredFile::NewFileBudget::LIMIT, within: StoredFile::NewFileBudget::WINDOW, scope: StoredFile::NewFileBudget::SCOPE,
        by: -> { Current.user&.id || request.remote_ip },
        with: -> { head :too_many_requests }

      def create
        authorize Resource.new(project: @project), :create?
        embed = Embed.from_address(params[:address], by: Current.user, workspace: @workspace) if @workspace.file_type_on?(:embed)
        return head(:unprocessable_content) unless embed

        render json: { sgid: embed.attachable_sgid, content_type: Embed::CONTENT_TYPE, provider: embed.provider_label,
                       html: render_to_string(partial: "embeds/editor_embed", formats: :html, locals: { embed: }) }
      end
    end
  end
end
