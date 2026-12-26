# frozen_string_literal: true

module UI
  # # Sensitive input
  #
  # A field for a password, a token or an API key, with a button that shows what is in it.
  #
  # ## Use when
  # - The person types or pastes a secret and needs to check it.
  #
  # ## Don't use when
  # - The value isn't secret. Use `input`.
  # - The person only copies the value and may see it. Use `copy`.
  #
  # ## Accessibility contract
  # - **Guarantees:** a real label or an `aria-label`; a button named by what it
  #   will do, "Show API key" or "Hide API key"; no spelling check, because some
  #   browsers send the text they check to a server.
  # - **You supply:** `label:` as a noun, and the right `autocomplete:` for a password.
  #
  # ## Related
  # `input` · `copy` · `input_otp` · `form_field`
  # @logical_path Forms & Inputs
  class SensitiveInputComponentPreview < ViewComponent::Preview
    include UIHelper

    # @!group Examples

    # A password being chosen, so a password manager offers a new one.
    def default
    end

    # A key the person may read. Copy puts it on the clipboard and leaves it masked.
    def copyable
    end

    # The form field writes the label, so the input takes its name from `label:` instead.
    def in_a_form_field
    end

    # @!endgroup

    # @!group Reference

    # ## Don't — send a saved password back
    #
    # A `value:` is in the page's HTML for anyone who opens it, masked or not. Leave a
    # password empty and say that leaving it empty keeps the old one.
    # @label Don't · a saved password
    def dont_send_a_saved_password
    end

    # @!endgroup
  end
end
