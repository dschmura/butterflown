module Workspaces
  # What the admins did here, newest first, a page at a time, as Moderation::AuditLog lets one admin read it.
  # See /docs/developer/moderation.
  class AuditLogsController < ApplicationController
    include WorkspaceScoped

    def show
      authorize :moderation, :audit_log?
      @page = ::Moderation::AuditLog.new(@workspace, Current.user).page(after: params[:older_than])
    end
  end
end
