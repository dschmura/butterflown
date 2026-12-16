class Workspace < ApplicationRecord
  # What a workspace's admins lowered below the app's limits in config/stored_files.yml, stored as
  # { "pdf" => { "size" => 1_000_000 } }; { "pdf" => { "enabled" => false } } turns a file type off.
  module FileLimits
    extend ActiveSupport::Concern

    FILE_LIMIT_ERRORS = "stored_files.limits.errors".freeze

    included do
      validate :file_limits_within_the_apps_ceilings, if: :file_limits_changed?
    end

    # The workspace's value, never above the app's; false when the file type is off, in the app or here. Raises for a file type or key the app lacks.
    def file_limit(file_type, key)
      ceilings = StoredFiles.config[file_type.to_sym]
      raise ArgumentError, "no file type #{file_type}" unless ceilings.is_a?(Hash)
      return false if ceilings[:enabled] == false

      ceiling = ceilings[key.to_sym]
      raise ArgumentError, "no #{key} limit for #{file_type}" unless ceiling
      return false unless file_type_on?(file_type)

      [ ceiling, integer_limit(file_type, key, own_file_limits.dig(file_type.to_s, key.to_s)) ].compact.min
    end

    # Neither the app nor this workspace turned it off. An embed has no size, so this is all its setting answers.
    def file_type_on?(file_type)
      StoredFiles.config[file_type.to_sym][:enabled] != false && own_file_limits.dig(file_type.to_s, "enabled") != false
    end

    private

    # Stored data is never trusted to raise: anything but an Integer is ignored, and says so in the log.
    def integer_limit(file_type, key, value)
      return value if value.nil? || value.is_a?(Integer)

      Rails.logger.warn("workspace #{id}: file_limits #{file_type} #{key} is not a whole number, using the app's limit")
      nil
    end

    def own_file_limits
      file_limits.is_a?(Hash) ? file_limits.deep_stringify_keys.select { |_, limits| limits.is_a?(Hash) } : {}
    end

    def file_limits_within_the_apps_ceilings
      return file_limit_error(:invalid) unless file_limits.is_a?(Hash) && file_limits.values.all?(Hash)

      own_file_limits.each do |file_type, limits|
        ceilings = StoredFiles.config[file_type.to_sym]
        next file_limit_error(:unknown_file_type, file_type:) unless ceilings.is_a?(Hash)
        next if ceilings[:enabled] == false

        limits.each { |key, value| check_file_limit(file_type, key, value, ceilings[key.to_sym]) }
      end
    end

    def file_limit_error(type, **details)
      errors.add(:file_limits, type, **details, message: I18n.t(type, scope: FILE_LIMIT_ERRORS, **file_limit_words(details)))
    end

    def file_limit_words(details)
      file_type, key, ceiling = details.values_at(:file_type, :key, :ceiling)
      words = { file_type: file_limit_label(:file_types, file_type) }
      words[:limit] = file_limit_label(:keys, key) if key
      words[:max] = file_limit_ceiling_words(key, ceiling) if ceiling
      words
    end

    def file_limit_label(table, name)
      path = "stored_files.limits.#{table}.#{name}"
      I18n.exists?(path) ? I18n.t(path) : name.to_s
    end

    def file_limit_ceiling_words(key, ceiling)
      return ActiveSupport::NumberHelper.number_to_human_size(ceiling) if key == "size"

      I18n.t(key, scope: "stored_files.limits.values", count: ActiveSupport::NumberHelper.number_to_delimited(ceiling))
    end

    def check_file_limit(file_type, key, value, ceiling)
      return file_limit_error(:not_a_boolean, file_type:) if key == "enabled" && ![ true, false ].include?(value)
      return if key == "enabled"
      return file_limit_error(:unknown_key, file_type:, key:) unless ceiling

      if !value.is_a?(Integer) then file_limit_error(:not_an_integer, file_type:, key:)
      elsif value < 1 then file_limit_error(:below_minimum, file_type:, key:)
      elsif value > ceiling then file_limit_error(:above_ceiling, file_type:, key:, ceiling:)
      end
    end
  end
end
