class Membership
  # How a member appears when mentioned in this community: approve each mention first, or okay appearing.
  module MentionSetting
    extend ActiveSupport::Concern

    included do
      enum :mention_setting, { approve: "approve", okay: "okay" }, prefix: true, validate: true
    end
  end
end
