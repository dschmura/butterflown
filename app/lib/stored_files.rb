# What a stored file may be, from config/stored_files.yml; read a limit as `image[:size]`, since `size` is also Hash#size.
# See /docs/developer/stored-files.
module StoredFiles
  FILE_TYPES = %i[image svg pdf audio video caption embed].freeze

  module_function

  def config
    @config ||= load_config
  end

  # A fork keeps its own file, so a section added upstream may never reach it: that file type is off there, never an error.
  def load_config
    options_from(FILE_TYPES.index_with { { enabled: false } }.merge(Rails.application.config_for(:stored_files).compact))
      .tap { |options| options.sweep_after = options.sweep_after.seconds }
  end

  # The largest size any file type that is on takes, so a stored file holds what a fork's raised ceiling lets through.
  def largest_size
    usual = config.values.grep(Hash).reject { it[:enabled] == false }.filter_map { it[:size] }
    [ *usual, (LongerVideos.bytes if LongerVideos.enabled?) ].compact.max
  end

  # The words an upload route refuses a file type with; "Audio" and "Video" are mass nouns, so they take "is".
  def turned_off_sentence(file_type)
    key = file_type.to_sym.in?(%i[audio video]) ? "file_type_turned_off_mass" : "file_type_turned_off"
    I18n.t("stored_files.#{key}", file_type: I18n.t("stored_files.limits.file_types.#{file_type}"))
  end

  def media_unavailable_sentence(file_type) = I18n.t(file_type.to_sym == :video ? "stored_files.media_unavailable_video" : "stored_files.media_unavailable")

  def options_from(value)
    return value unless value.is_a?(Hash)

    value.each_with_object(ActiveSupport::OrderedOptions.new) { |(key, nested), options| options[key] = options_from(nested) }
  end
  private_class_method :options_from
end
