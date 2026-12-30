# Be sure to restart your server when you modify this file.

# Configure parameters to be partially matched (e.g. passw matches password) and filtered from the log file.
# Use this to limit dissemination of sensitive information.
# See the ActiveSupport::ParameterFilter documentation for supported notations and behaviors.
Rails.application.config.filter_parameters += [
  :passw, :email, :secret, :token, :_key, :crypt, :salt, :certificate, :otp, :ssn, :cvv, :cvc,
  # Personal data beyond the Rails default: names on the profile and signup forms.
  :first_name, :last_name,
  # Free text written to the author or the admins: a removal request's or flag's reason, an author's note, a block
  # report's note. Named here, since encryption filters an attribute only once its model has loaded.
  :reason, /\Anote\z/,
  # What a member writes into a memory (its title, when and where, its words, a caption), and who they share it with; matched at any depth.
  "memory.title", :moment_attributes, :words, :alt_text, :taken_on, :place, :content_warning, :person_ids,
  # Who a member mentions: a person, or a typed name for someone who isn't a member.
  :mentioned_user_id, :typed_name, :who_ids, :who_others,
  # What a member searches for, often a name, and the words they tag with.
  /\Aq\z/, :tag_others,
  # Joining: who an admin invites, the years a member was there, the admins' welcome and invitation message.
  :invitee_name, :arrived_year, :left_year, :welcome, :invitation_message,
  # An upload's file name (`blob[filename]`), which the app never stores; also hides every blob's stored
  # filename wherever a record is inspected (console, error messages), legacy blobs' included.
  :filename,
  :transcript,
  # A document's text, which names its files, and a pasted link, which may be unlisted.
  /\Abody\z/, /\Aaddress\z/
]
