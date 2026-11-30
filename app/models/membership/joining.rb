class Membership
  # A new member's first steps: welcome, code of conduct, mentions, profile; joining_step is nil once
  # they are done. See /docs/developer/joining.
  module Joining
    extend ActiveSupport::Concern

    # A step's form arrived when the member was on another step.
    class OutOfStep < StandardError; end

    # Neither "approve" nor "okay".
    class UnknownMentionSetting < ArgumentError; end

    STEPS = %w[welcome guidelines mentions profile].freeze
    EARLIEST_YEAR = 1900

    included do
      enum :joining_step, STEPS.index_by(&:itself), prefix: :joining, validate: { allow_nil: true }

      with_options on: :joining_profile do
        validates :arrived_year, :left_year, presence: true
        validates :arrived_year, :left_year, numericality: { only_integer: true, greater_than_or_equal_to: EARLIEST_YEAR,
                                                             less_than_or_equal_to: -> { Date.current.year } },
                                             allow_nil: true
        validate :left_after_arriving
      end
    end

    def joining? = joining_step.present?

    def welcomed!
      advance_from!("welcome")
    end

    def accept_guidelines!
      transaction do
        advance_from!("guidelines")
        user.accept_code_of_conduct!(workspace: workspace)
      end
    end

    def choose_mention_setting!(setting)
      raise UnknownMentionSetting, "unknown mention setting #{setting.inspect}" unless self.class.mention_settings.key?(setting.to_s)

      advance_from!("mentions", mention_setting: setting)
    end

    # The last step: their name, and the years they arrived and left. False, with errors, when something is missing.
    def finish_profile(first_name:, last_name:, arrived_year:, left_year:, arrived_year_approximate: false, left_year_approximate: false)
      raise OutOfStep unless joining_step == "profile"

      user.assign_attributes(first_name: first_name, last_name: last_name)
      assign_attributes(arrived_year: arrived_year.presence, left_year: left_year.presence,
                        arrived_year_approximate: arrived_year_approximate, left_year_approximate: left_year_approximate)
      profile_valid = valid?(:joining_profile)
      user.errors.each { |error| errors.import(error) } unless user.valid?
      return false unless profile_valid && user.errors.none?

      transaction do
        user.save!
        self.joining_step = nil
        save!
      end
      true
    end

    private

    def advance_from!(step, **changes)
      with_lock do
        raise OutOfStep unless joining_step == step

        update!(joining_step: STEPS[STEPS.index(step) + 1], **changes)
      end
    end

    def left_after_arriving
      return unless arrived_year && left_year && left_year < arrived_year

      errors.add(:left_year, :before_arriving)
    end
  end
end
