module Workspaces
  # What the admins did here, newest first, as Moderation::AuditLog lets one admin read it. See /docs/developer/moderation.
  class AuditLogsController < ApplicationController
    include WorkspaceScoped

    def show
      authorize :moderation, :audit_log?
      @pagy, @entries = pagy(:offset, ::Moderation::AuditLog.new(@workspace, Current.user).entries, limit: 50)
    end
  end
end
