limit = Rails.configuration.x.invitations.recipient_daily_limit
unless limit.is_a?(Integer) && limit >= 1
  raise ArgumentError, "config.x.invitations.recipient_daily_limit must be an Integer of at least 1, got #{limit.inspect}"
end

lifetime = Rails.configuration.x.invitations.lifetime
unless lifetime.is_a?(ActiveSupport::Duration) && lifetime.between?(2.days, 30.days) && (lifetime.to_i % 1.day.to_i).zero?
  raise ArgumentError, "config.x.invitations.lifetime must be a whole number of days from 2.days to 30.days, got #{lifetime.inspect}"
end
