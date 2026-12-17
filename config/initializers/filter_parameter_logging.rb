# Be sure to restart your server when you modify this file.

# Configure parameters to be partially matched (e.g. passw matches password) and filtered from the log file.
# Use this to limit dissemination of sensitive information.
# See the ActiveSupport::ParameterFilter documentation for supported notations and behaviors.
Rails.application.config.filter_parameters += [
  :passw, :email, :secret, :token, :_key, :crypt, :salt, :certificate, :otp, :ssn, :cvv, :cvc,
  # Personal data beyond the Rails default: names on the profile and signup forms.
  :first_name, :last_name,
  # An upload's file name (`blob[filename]`), which the app never stores; also hides every blob's stored
  # filename wherever a record is inspected (console, error messages), legacy blobs' included.
  :filename,
  :transcript,
  # A document's text, which names its files, and a pasted link, which may be unlisted.
  /\Abody\z/, /\Aaddress\z/
]
