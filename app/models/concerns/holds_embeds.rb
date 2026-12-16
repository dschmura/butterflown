# The embeds a rich text names, kept with the record that wrote it. Included by WritesRichTextFiles; see /docs/developer/embeds.
module HoldsEmbeds
  extend ActiveSupport::Concern

  NODE_ATTRIBUTES_KEPT = %w[sgid content-type].freeze

  included { has_many :embeds, as: :holder, dependent: :destroy }

  # An embed is shown to whoever sees the text's files, unless a holder says otherwise.
  def embed_visible_to?(user, embed) = stored_file_visible_to?(user, embed)

  private

  # { node => embed, or nil for one since deleted }
  def embeds_named(nodes)
    ids = nodes.to_h { |node| [ node, model_id(node["sgid"], Embed) ] }.compact
    embeds = Embed.where(id: ids.values).index_by(&:id)
    ids.transform_values { |id| embeds[id] }
  end

  def decide_embeds(named, by:)
    named.values.uniq.index_with do |embed|
      if embed.nil? then :drop
      elsif embed.holder_type == self.class.polymorphic_name && embed.holder_id == id && persisted? then :keep
      elsif embed.holder_id.nil? && embed.creator_id == by.id then :claim
      elsif embed.visible_to?(by) then :remake
      else :drop
      end
    end
  end

  # One pasted from other writing is made again here from its public address, so each has one holder to answer for it.
  def write_embeds(named, decided, by:, workspace:)
    kept = decided.to_h { |embed, verb| [ embed, kept_embed(embed, verb, by:, workspace:) ] }
    named.each do |node, embed|
      if kept[embed] then name_embed(node, kept[embed])
      elsif decided[embed] == :remake then link_instead(node, embed)
      else node.remove
      end
    end
    embeds.where.not(id: kept.values.compact.map(&:id)).destroy_all
  end

  def kept_embed(embed, verb, by:, workspace:)
    case verb
    when :keep then embed.tap(&:check_again_if_old)
    when :claim then embed.claim!(holder: self) || raise(StoredFile::Holding::NotClaimable, "embed #{embed.id} was taken meanwhile")
    when :remake then Embed.from_address(embed.page_url, by:, workspace:, holder: self) if workspace.file_type_on?(:embed)
    end
  end

  def name_embed(node, embed)
    node["sgid"] = embed.attachable_sgid
    (node.attribute_nodes.map(&:name) - NODE_ATTRIBUTES_KEPT).each { |name| node.remove_attribute(name) }
  end

  def link_instead(node, embed)
    link = node.document.create_element("a", embed.page_url, href: embed.page_url)
    node.replace(link)
  end
end
