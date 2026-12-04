# While an account waits to be deleted, every page asks first whether to cancel; anything else is refused until then.
# Skips are listed in spec/code_smells/pending_deletion_is_asked_first_spec.rb. See /docs/developer/leaving.
module AsksAboutPendingDeletion
  extend ActiveSupport::Concern

  included do
    before_action :ask_about_pending_deletion
  end

  class_methods do
    def skip_deletion_question(**options)
      skip_before_action :ask_about_pending_deletion, **options
    end
  end

  private

  def ask_about_pending_deletion
    return unless Current.user&.deletion_pending?
    return head(:forbidden) unless request.format.html? && (request.get? || request.head?)

    redirect_to deletion_question_path
  end
end
