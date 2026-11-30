# An account made through Google or GitHub completes itself (names, the code of conduct) before it can do
# anything else; each skip is listed in spec/code_smells/account_completion_is_required_spec.rb.
module RequiresCompletedAccount
  extend ActiveSupport::Concern

  included do
    before_action :require_completed_account
  end

  class_methods do
    def skip_account_completion_requirement(**options)
      skip_before_action :require_completed_account, **options
    end
  end

  private

  def require_completed_account
    return unless authenticated? && Current.user.awaiting_completion?
    return head(:forbidden) unless request.format.html?

    session[:return_to_after_completing] = request.fullpath if request.get?
    redirect_to account_completion_path
  end
end
