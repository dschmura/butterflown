# Butterflown asks everyone to agree to its code of conduct, so CODE_OF_CONDUCT is on unless set off. Runs before
# signup.rb reads it. Tests keep the template's default, off, and turn it on where they need it.
Rails.configuration.x.code_of_conduct.required = ENV.fetch("CODE_OF_CONDUCT", "on") unless Rails.env.test?
