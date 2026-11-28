module Moderation
  # An item admins handle and close once. Includers define #involved, everyone the item is about.
  # See /docs/developer/moderation.
  module Handled
    extend ActiveSupport::Concern

    include Audited

    class AlreadyResolved < StandardError; end

    included do
      belongs_to :resolved_by, class_name: "User", optional: true

      scope :open, -> { where(resolved_at: nil) }
    end

    def open? = resolved_at.nil?

    def handlers = Moderation.admins_for(workspace, involving: involved)

    def handled_by?(user) = user.present? && handlers.include?(user)

    private

    def close!(by:, **attributes)
      transaction do
        lock!
        raise AlreadyResolved unless open?

        update!(resolved_by: by, resolved_at: Time.current, **attributes)
        yield if block_given?
        audit!("#{model_name.param_key}.resolved", by: by, metadata: { "resolved_by" => by.id, **attributes.stringify_keys })
      end
    end
  end
end
