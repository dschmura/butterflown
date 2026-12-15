# New digests are Argon2; a BCrypt digest from before still verifies until a sign-in upgrades it. See /docs/developer/security.
class Argon2ReadingBcrypt
  BCRYPT_PREFIXES = %w[$2a$ $2b$ $2y$].freeze
  BCRYPT_READS_BYTES = 72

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

  # Past 72 bytes the password typed may not be the one BCrypt stored, though it matched.
  def upgradable?(digest, password) = outdated?(digest) && password.to_s.bytesize <= BCRYPT_READS_BYTES

  # While BCrypt digests remain, an attempt that signs no one in pays both hashes, so its duration names no account.
  def pay_for_failure(password, digest)
    hash_password(password) if digest.nil? || outdated?(digest)
    @bcrypt.verify_password(password, timing_bcrypt_digest) unless outdated?(digest)
    false
  end

  private

  def algorithm_for(digest) = outdated?(digest) ? @bcrypt : @argon2

  def timing_bcrypt_digest = @timing_bcrypt_digest ||= @bcrypt.hash_password(SecureRandom.hex)
end
