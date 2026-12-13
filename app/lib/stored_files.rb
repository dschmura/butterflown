# What a stored file may be, from config/stored_files.yml; read a limit as `image[:size]`, since `size` is also Hash#size.
# See /docs/developer/stored-files.
module StoredFiles
  module_function

  def config
    @config ||= options_from(Rails.application.config_for(:stored_files)).tap { |options| options.sweep_after = options.sweep_after.seconds }
  end

  # The largest size any file type that is on takes, so a stored file holds what a fork's raised ceiling lets through.
  def largest_size = config.values.grep(Hash).reject { it[:enabled] == false }.filter_map { it[:size] }.max

  def options_from(value)
    return value unless value.is_a?(Hash)

    value.each_with_object(ActiveSupport::OrderedOptions.new) { |(key, nested), options| options[key] = options_from(nested) }
  end
  private_class_method :options_from
end
