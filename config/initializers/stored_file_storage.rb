%i[workspace_storage app_storage].each do |setting|
  limit = Rails.application.config_for(:stored_files)[setting]
  next if limit.nil? || (limit.is_a?(Integer) && limit.positive?)

  raise ArgumentError, "#{setting} in config/stored_files.yml must be a whole number of bytes, or blank for no limit, got #{limit.inspect}"
end
