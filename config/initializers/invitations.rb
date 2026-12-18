limit = Rails.configuration.x.invitations.recipient_daily_limit
unless limit.is_a?(Integer) && limit >= 1
  raise ArgumentError, "config.x.invitations.recipient_daily_limit must be an Integer of at least 1, got #{limit.inspect}"
end
