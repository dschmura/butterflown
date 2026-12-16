class StoredFile < ApplicationRecord
  # Times a sealing or a cleaning and publishes it as `<name>.stored_file`. See /docs/developer/stored-files.
  module Timing
    module_function

    # Not `instrument`: that would raise a failing subscriber's error here, and put the work's own error in the payload.
    def publish(name, stored_file, bytes:)
      event = ActiveSupport::Notifications::Event.new("#{name}.stored_file", nil, nil, nil, { id: stored_file.id, kind: stored_file.kind, bytes: })
      event.start!
      result = yield
      event.finish!
      tell_subscribers(event)
      result
    end

    def tell_subscribers(event)
      ActiveSupport::Notifications.publish_event(event)
    rescue StandardError, ScriptError => error
      Rails.error.report(error, handled: true, severity: :warning, context: { stored_file_id: event.payload[:id] }, source: event.name)
    end
  end
end
