require "rails_helper"

RSpec.describe PasswordSignIn, type: :model do
  def attempt(email:, password:)
    described_class.new(email_address: email, password: password)
  end

  def with_bcrypt_digest(user)
    user.tap { |record| record.update_column(:password_digest, BCrypt::Password.create("SecureP@ssw0rd123!", cost: BCrypt::Engine::MIN_COST)) }
  end

  it "upgrades a BCrypt digest to Argon2 when its password signs in" do
    user = with_bcrypt_digest(create(:user))

    attempt(email: user.email_address, password: "SecureP@ssw0rd123!").user

    expect(user.reload.password_digest).to start_with("$argon2")
  end

  it "leaves a BCrypt digest alone on a wrong password" do
    user = with_bcrypt_digest(create(:user))

    attempt(email: user.email_address, password: "wrongpassword").user

    expect(user.reload.password_digest).to start_with("$2")
  end

  it "leaves a locked account's BCrypt digest alone, even on its right password" do
    user = with_bcrypt_digest(create(:user, locked_at: Time.current, failed_login_attempts: User::Password::MAX_FAILED_ATTEMPTS))

    attempt(email: user.email_address, password: "SecureP@ssw0rd123!").user

    expect(user.reload.password_digest).to start_with("$2")
  end

  it "returns the user for the right password" do
    user = create(:user, password: "SecureP@ssw0rd123!")
    sign_in = attempt(email: user.email_address, password: "SecureP@ssw0rd123!")

    signed_in = sign_in.user

    expect(signed_in).to eq(user)
  end

  it "returns no user for a wrong password, carries the generic error, and counts the attempt" do
    user = create(:user)
    sign_in = attempt(email: user.email_address, password: "wrongpassword")

    signed_in = sign_in.user

    expect(signed_in).to be_nil
    expect(sign_in.errors.full_messages).to eq([ I18n.t("sessions.create.failure") ])
    expect(user.reload.failed_login_attempts).to eq(1)
  end

  it "gives an unknown address exactly the error a wrong password gets" do
    user = create(:user)
    unknown = attempt(email: "ghost@example.com", password: "anything")
    wrong = attempt(email: user.email_address, password: "wrongpassword")

    unknown.user
    wrong.user

    expect(unknown.errors.full_messages).to eq(wrong.errors.full_messages)
  end

  it "pays for a failure on an unknown address, so it takes as long as a wrong password" do
    allow(User::Password::HASHING).to receive(:pay_for_failure).and_call_original

    attempt(email: "ghost@example.com", password: "anything").user

    expect(User::Password::HASHING).to have_received(:pay_for_failure).with("anything", nil)
  end

  it "pays for a failure on a wrong password, whichever hash its digest is" do
    user = with_bcrypt_digest(create(:user))
    allow(User::Password::HASHING).to receive(:pay_for_failure).and_call_original

    attempt(email: user.email_address, password: "wrongpassword").user

    expect(User::Password::HASHING).to have_received(:pay_for_failure).with("wrongpassword", user.password_digest)
  end

  it "pays for a failure on a locked account's right password, so its duration doesn't confirm the password" do
    user = create(:user, locked_at: Time.current, failed_login_attempts: User::Password::MAX_FAILED_ATTEMPTS)
    allow(User::Password::HASHING).to receive(:pay_for_failure).and_call_original

    attempt(email: user.email_address, password: "SecureP@ssw0rd123!").user

    expect(User::Password::HASHING).to have_received(:pay_for_failure)
  end

  it "pays nothing extra for a sign-in that succeeds" do
    user = create(:user)
    allow(User::Password::HASHING).to receive(:pay_for_failure).and_call_original

    attempt(email: user.email_address, password: "SecureP@ssw0rd123!").user

    expect(User::Password::HASHING).not_to have_received(:pay_for_failure)
  end

  it "hashes for an account without a password too, so a passwordless account answers no faster than a missing one" do
    user = create(:user)
    user.update_column(:password_digest, nil)
    allow(User::Password::HASHING).to receive(:pay_for_failure).and_call_original

    signed_in = attempt(email: user.email_address, password: "anything").user

    expect(signed_in).to be_nil
    expect(User::Password::HASHING).to have_received(:pay_for_failure).with("anything", nil)
  end

  it "refuses a locked account even with the right password, with the same error, and leaves the count alone" do
    user = create(:user, password: "SecureP@ssw0rd123!")
    5.times { user.register_failed_login! }
    sign_in = attempt(email: user.email_address, password: "SecureP@ssw0rd123!")

    signed_in = sign_in.user

    expect(signed_in).to be_nil
    expect(sign_in.errors.full_messages).to eq([ I18n.t("sessions.create.failure") ])
    expect(user.reload.failed_login_attempts).to eq(5)
  end

  it "checks the password of a locked account anyway, so a lock answers no faster than a wrong password" do
    user = create(:user)
    5.times { user.register_failed_login! }
    locked = User.find(user.id)
    allow(User).to receive(:find_by).and_return(locked)
    allow(locked).to receive(:authenticate).and_call_original

    attempt(email: locked.email_address, password: "wrongpassword").user

    expect(locked).to have_received(:authenticate).with("wrongpassword")
  end

  it "does not count a blank password as an attempt" do
    user = create(:user)
    sign_in = attempt(email: user.email_address, password: "")

    signed_in = sign_in.user

    expect(signed_in).to be_nil
    expect(sign_in.errors.full_messages).to eq([ I18n.t("sessions.create.failure") ])
    expect(user.reload.failed_login_attempts).to eq(0)
  end
end
