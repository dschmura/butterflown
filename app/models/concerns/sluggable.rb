# The slug comes from the first name and outlives a rename: open pages, sent links and the shared preset find
# the record by it. Override slug_taken? to scope uniqueness.
module Sluggable
  extend ActiveSupport::Concern

  included do
    before_validation :generate_slug, if: -> { name.present? && slug.blank? }
  end

  private

  def generate_slug
    prefix = self.class.name.underscore.parameterize
    base_slug = name.parameterize
    base_slug = "#{prefix}-#{SecureRandom.hex(4)}" if base_slug.blank?
    self.slug = base_slug
    counter = 1
    while slug_taken?(slug)
      self.slug = "#{base_slug}-#{counter}"
      counter += 1
    end
  end

  def slug_taken?(candidate)
    self.class.where.not(id: id).exists?(slug: candidate)
  end
end
