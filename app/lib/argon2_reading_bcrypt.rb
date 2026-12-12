# New digests are Argon2; a BCrypt digest from before still verifies until a sign-in upgrades it. See /docs/developer/security.
class Argon2ReadingBcrypt
  BCRYPT_PREFIXES = %w[$2a$ $2b$ $2y$].freeze

  def initialize
    @argon2 = ActiveModel::SecurePassword::Argon2Password.new
    @bcrypt = ActiveModel::SecurePassword::BCryptPassword.new
  end

  def hash_password(password) = @argon2.hash_password(password)

  def verify_password(password, digest) = algorithm_for(digest).verify_password(password, digest)

  def password_salt(digest) = algorithm_for(digest).password_salt(digest)

  # Argon2 reads the whole password, so there is no length to refuse.
  def validate(_record, _attribute); end

  def algorithm_name = :argon2

  def outdated?(digest) = digest.to_s.start_with?(*BCRYPT_PREFIXES)

  private

  def algorithm_for(digest) = outdated?(digest) ? @bcrypt : @argon2
end
