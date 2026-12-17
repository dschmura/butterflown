# What every route that stores a posted file shares: one budget per user, the size limits, and the refusal's redirect.
# See /docs/developer/stored-files.
module ChecksUploads
  extend ActiveSupport::Concern

  included do
    rate_limit to: StoredFile::NewFileBudget::LIMIT, within: StoredFile::NewFileBudget::WINDOW, scope: StoredFile::NewFileBudget::SCOPE,
      by: -> { Current.user&.id || request.remote_ip }, only: :create,
      with: -> { refuse_upload t("direct_uploads.rate_limited") }
  end

  private

  # A limit of zero is a file type turned off, for the app or the workspace; svg answers to its own limit as well as images'.
  def size_refusal(holder, kind, type, size, workspace: holder.try(:workspace))
    limits = { kind.to_sym => StoredFile.new(holder:, workspace:, kind:).limit_for(:size) }
    limits[:svg] = svg_limit(holder, workspace) if type == StoredFile::SVG_CONTENT_TYPE
    off = limits.find { |file_type, limit| !limit || limit.zero? || StoredFiles.config[file_type][:enabled] == false }
    return StoredFiles.turned_off_sentence(off.first) if off

    max = limits.values.min
    t("direct_uploads.too_large", max: ActiveSupport::NumberHelper.number_to_human_size(max)) if size > max
  end

  def svg_limit(holder, workspace)
    workspace && (holder.nil? || holder.workspace_file_limits_apply?) ? workspace.file_limit(:svg, :size) : StoredFiles.config[:svg][:size]
  end

  def refuse_upload(message)
    redirect_to url_from(request.referer) || root_path, status: :see_other, alert: message
  end
end
