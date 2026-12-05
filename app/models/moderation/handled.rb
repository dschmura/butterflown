module Moderation
  # An item admins handle and close once, re-checking under its lock who handles it. Includers define
  # #involved, everyone the item is about. See /docs/developer/moderation.
  module Handled
    extend ActiveSupport::Concern

    include Audited

    class AlreadyResolved < StandardError; end
    class NotTheirsToHandle < StandardError; end

    included do
      belongs_to :resolved_by, class_name: "User", optional: true

      scope :open, -> { where(resolved_at: nil) }
    end

    def open? = resolved_at.nil?

    # A page routing many items passes one Routing; an act passes none, so it re-reads who handles it.
    def handlers(routing: nil) = (routing || Routing.new(workspace)).handlers(involving: involved_ids(routing: routing))

    def handled_by?(user, routing: nil) = user.present? && handlers(routing: routing).include?(user)

    # Who raised it is for those who act on it, and the one who raised it; an admin it is about,
    # who sees it but can't act, isn't told.
    def raised_by_shown_to?(user) = user.present? && (user == raised_by || handled_by?(user))

    private

    def close!(by:, **attributes)
      transaction do
        lock!
        raise AlreadyResolved unless open?
        raise NotTheirsToHandle unless handled_by?(by)

        update!(resolved_by: by, resolved_at: Time.current, **attributes)
        yield if block_given?
        audit!("#{model_name.param_key}.resolved", by: by, metadata: { "resolved_by" => by.id, **attributes.stringify_keys })
      end
    end
  end
end
