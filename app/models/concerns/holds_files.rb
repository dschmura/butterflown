# What a model holding stored files answers about them: who owns one, who sees it, who gets its original.
# The defaults query the holder's own records, never Current. See /docs/developer/stored-files.
module HoldsFiles
  extend ActiveSupport::Concern

  included do
    has_many :stored_files, as: :holder, dependent: :destroy
  end

  def stored_file_owner(stored_file) = stored_file.uploader

  def stored_file_visible_to?(user, stored_file) = user == stored_file_owner(stored_file)

  def stored_file_original_for?(user, stored_file) = user == stored_file_owner(stored_file)

  # Whether everyone sees the file cut to its owner's crop: avatars and logos.
  def stored_file_cropped?(_stored_file) = false

  # A holder's own lower limits, e.g. { image: { size: 5.megabytes } }.
  def stored_file_limits = {}

  # Whether its workspace's own file limits govern its files; avatars and logos keep the app's.
  def workspace_file_limits_apply? = false
end
