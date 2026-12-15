# One password sign-in attempt: every failure carries the same error and costs one hash.
# See /docs/developer/security (Password sign-in).
class PasswordSignIn
  include ActiveModel::Model
  include ActiveModel::Attributes

  attribute :email_address, :string
  attribute :password, :string

  def user
    return @user if defined?(@user)

    @user = authenticated_user
    errors.add(:base, :failure, message: I18n.t("sessions.create.failure")) if @user.nil?
    @user
  end

  private

  def authenticated_user
    return if password.blank?

    candidate = User.find_by(email_address: email_address)
    digest = candidate.password_digest if candidate&.has_password?
    matched = digest.present? && candidate.authenticate(password)
    return candidate.tap { |user| user.upgrade_password_digest(password) } if matched && !candidate.locked?

    # Every attempt that signs no one in costs the same, a locked account's right password included.
    User::Password::HASHING.pay_for_failure(password, digest)
    candidate.register_failed_login! if candidate && !candidate.locked?
    nil
  end
end
