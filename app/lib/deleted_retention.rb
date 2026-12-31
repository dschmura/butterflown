# How long deleted documents, projects and workspaces are kept before PurgeDeletedRecordsJob destroys them.
# See /docs/developer/architecture (Deletion).
module DeletedRetention
  SETTING = "DELETED_RETENTION_DAYS"
  DEFAULT_DAYS = 30

  class Unreadable < StandardError; end

  module_function

  # Nil for forever: asked for, or because the setting can't be read.
  def days(env = ENV)
    setting = env[SETTING].to_s.strip
    return DEFAULT_DAYS if setting.empty?

    setting.to_i if setting.match?(/\A[1-9]\d{0,4}\z/)
  end

  def cutoff(env = ENV) = days(env)&.days&.ago

  def problem(env = ENV)
    return if days(env) || env[SETTING].strip == "never"

    "#{SETTING} is #{env[SETTING].inspect}, so nothing deleted is removed. Use a whole number of days, 1 or more, or never."
  end
end
