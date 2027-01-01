# Fork recipe: /docs/developer/rich-text-images.
module WritesRichTextFiles
  extend ActiveSupport::Concern
  # Below this concern in any include order, so a writer's answers override the holder defaults.
  include HoldsFiles
  include HoldsEmbeds

  included do
    class_attribute :rich_text_with_files, instance_writer: false
  end

  class_methods do
    def writes_rich_text_files(name) = self.rich_text_with_files = name
  end

  REFUSED_BEFORE_WRITING = %i[file_from_another_workspace file_not_visible file_not_copyable file_original_removed].freeze
  # What a stored file's node never keeps: the file says these itself, to whoever may see it.
  NODE_ATTRIBUTES_STRIPPED = %w[url filename filesize content].freeze

  REFUSED_WHILE_WRITING = { SettledRichText::Unsettled => :unreadable, StoredFile::Holding::NotCopyable => :file_not_ready, StoredFile::Holding::NotClaimable => :file_changed }.freeze

  # Rich text is the workspace's own content, so its admins' file limits govern it.
  def workspace_file_limits_apply? = true

  def write(html, by:, workspace:)
    fragment = read_without_loose_html(html)
    nodes = fragment.find_all(ActionText::Attachment.tag_name)
    named, legacy = stored_files_and_blobs_named(nodes)
    decided = decide(named.values.uniq, by:, workspace:)
    named_embeds = embeds_named(nodes)
    decided_embeds = decide_embeds(named_embeds, by:, workspace:)
    copying = copy_count(decided) + decided_embeds.values.count(:remake)
    return self if refuse_before_writing(decided, legacy, by, copying, workspace)

    transaction(requires_new: true) do |transaction|
      give_back_on_rollback(transaction, copying, by)
      save! if new_record?
      rehomed = rehome_legacy_blobs(legacy).tap { name_by_blob(legacy) }
      settle(named, decided, rehomed, workspace:, by:)
      write_embeds(named_embeds, decided_embeds, by:, workspace:)
      save_text!(fragment)
    end
    self
  rescue *REFUSED_WHILE_WRITING.keys => error
    refuse([ REFUSED_WHILE_WRITING.find { |kind, _| error.is_a?(kind) }.last ])
  rescue ActiveRecord::RecordInvalid => error
    raise unless error.record.is_a?(StoredFile) && error.record.waiting_refused?

    tap { refuse_waiting(error.record.kind) }
  end

  # Whether a file this holder holds belongs to its written field. A holder holding files for that field alone may answer true.
  # A re-homed file belongs before its node names it, while the field still embeds the blob it came from.
  def stored_file_in_rich_text?(stored_file)
    rehomed_from = stored_file.details.to_h["rehomed_from_blob_id"]
    saved_stored_file_ids.include?(stored_file.id) || (rehomed_from.present? && embedded_blob_ids.include?(rehomed_from))
  end

  # Whoever sees the text may copy its files, and only its files: a logo the holder also holds stays put.
  def stored_file_copyable_by?(_user, stored_file) = stored_file_in_rich_text?(stored_file)

  # Where this holder's older blobs go as stored files. With no workspace, they stay blobs.
  def rehoming_workspace = try(:workspace)

  # Relations of the other records whose written field may embed the same blob. One embedded anywhere else stays a blob.
  def rehoming_neighbours(_workspace) = []

  # Who uploaded an older blob; they get its original, so never a guess, or anything a browser can write.
  def rehomed_uploader(_blob) = nil

  # The posted body as the editor redraws it after a refusal: without each pasted blob or embed the writer can't see, which it would name.
  def without_pasted(html, by: nil)
    fragment = read_without_loose_html(html)
    nodes = fragment.find_all(ActionText::Attachment.tag_name)
    _, legacy = stored_files_and_blobs_named(nodes)
    (pasted(legacy) + embeds_unseen(nodes, by)).each(&:remove)
    settled_naming_the_same(fragment)
  rescue SettledRichText::Unsettled
    "<p>#{ERB::Util.html_escape(ActionText::Fragment.wrap(html).to_plain_text)}</p>"
  end

  private

  def save_text!(fragment)
    public_send(:"#{written_field}=", settled_naming_the_same(fragment))
    save!
  end

  # Taking nodes out can change how the rest is read, so the text is settled again and must name only what was decided.
  def settled_naming_the_same(fragment)
    settled = SettledRichText.of(fragment.to_html)
    raise SettledRichText::Unsettled, "names other files once settled" unless names_in(settled) == names_in(fragment)

    settled.to_html
  end

  def names_in(fragment) = fragment.find_all(ActionText::Attachment.tag_name).map { |node| [ node["sgid"], node["url"] ] }

  # Action Text would draw a node's own HTML when its sgid names nothing.
  def read_without_loose_html(html)
    SettledRichText.of(html).tap do |fragment|
      fragment.find_all("#{ActionText::Attachment.tag_name}[content]").each do |node|
        node.remove unless SignedGlobalID.parse(node["sgid"], for: ActionText::Attachable::LOCATOR_NAME)
      end
      fragment.find_all(ActionText::Attachment.tag_name).each { |node| node.remove if model_id(node["sgid"], MemoryResource) } unless places_parts?
    end
  end

  # Whether a photo or file of a memory may stand in the text. Only in that memory's own words.
  def places_parts? = false

  def refuse_waiting(kind) = errors.add(written_field, :"#{kind}s_waiting", count: StoredFile::WAITING_LIMITS.fetch(kind))

  def stored_files_and_blobs_named(nodes)
    blobs = blobs_named(nodes)
    named = stored_files_named(nodes, blobs)
    [ named, blobs.except(*named.keys) ]
  end

  def settle(named, decided, rehomed, workspace:, by:)
    claim_waiting(decided)
    release_unnamed(decided.merge(rehomed.index_with(:keep)))
    rewrite(named, decided, copies_by_source(decided, workspace:, by:))
  end

  def claim_waiting(decided)
    claimed = decided.filter_map { |stored_file, verb| stored_file if verb == :claim }
    # For claim!'s count of each uploader's waiting recordings; an image has no such limit.
    preload(claimed.select { |stored_file| stored_file.kind.in?(StoredFile::WAITING_LIMITS) }, :uploader)
    claimed.each { |stored_file| stored_file.claim!(holder: self) }
  end

  # A slot's file and every child belong to the holder or a parent, never to the field, so a write never releases them.
  def release_unnamed(decided)
    named_ids = decided.filter_map { |stored_file, verb| stored_file.id if verb.in?(%i[keep claim]) }
    stored_files.where(slot: nil, parent_id: nil).where.not(id: named_ids).find_each { |stored_file| stored_file.release! if stored_file_in_rich_text?(stored_file) }
  end

  def copies_by_source(decided, workspace:, by:)
    sources = decided.filter_map { |stored_file, verb| stored_file if verb == :copy }
    # For copy_for's original check, which only a ready source reaches.
    preload(sources.select { |stored_file| stored_file.state == "ready" }, :original_attachment)
    sources.to_h { |stored_file| [ stored_file, stored_file.copy_for(holder: self, workspace:, by:) ] }
  end

  def decide(stored_files, by:, workspace:)
    held_elsewhere = stored_files.select { |stored_file| held_elsewhere_in?(stored_file, workspace) }
    preload(held_elsewhere, [ :holder, :uploader ])
    # Read at once, or Bullet reports the preload as unused whenever no holder's stored_file_copyable_by? reads it.
    held_elsewhere.each(&:uploader)
    held_elsewhere.filter_map(&:holder).uniq.group_by(&:class).each { |holder_class, holders| holder_class.try(:preload_stored_file_visibility, holders) }
    stored_files.index_with { |stored_file| decision(stored_file, by:, workspace:) }
  end

  def held_elsewhere_in?(stored_file, workspace)
    stored_file && !held?(stored_file) && stored_file.workspace_id == workspace.id && stored_file.holder_id
  end

  def preload(records, associations)
    ActiveRecord::Associations::Preloader.new(records:, associations:).call if records.any?
  end

  def rewrite(named, decided, copies)
    named.each do |node, stored_file|
      next node.remove if decided[stored_file] == :drop

      node["sgid"] = copies.fetch(stored_file, stored_file).attachable_sgid
      strip(node)
    end
  end

  def stored_files_named(nodes, blobs)
    rehomed = rehomed_files_for(blobs.values)
    ids = nodes.to_h { |node| [ node, stored_file_id(node["sgid"]) || rehomed[blobs[node]]&.id ] }.compact
    stored_files = StoredFile.where(id: ids.values).index_by(&:id)
    ids.transform_values { |id| stored_files[id] }
  end

  def blobs_named(nodes)
    nodes.reject { |node| stored_file_id(node["sgid"]) }.to_h { |node| [ node, blob_id(node["sgid"]) || StoredFile.legacy_blob(node)&.id ] }.compact
  end

  # A node naming its blob by address alone is a remote image to Action Text, which would drop the blob from embeds.
  # The editor posts back the address it drew from, and one RichTextImage.editor_address answered is never stored.
  def name_by_blob(legacy)
    blobs = ActiveStorage::Blob.where(id: legacy.values).index_by(&:id)
    legacy.each do |node, id|
      blob = blobs.fetch(id)
      node["sgid"] = blob.attachable_sgid
      node.remove_attribute("content")
      node["url"] = RichTextImage.path(blob, RichTextImage::EDITOR_SIZE) if RichTextImage.editor_address && node.key?("url") && blob.variable?
    end
  end

  # A posted blob the saved field does not embed was pasted from elsewhere, or never saved: Action Text rebuilds embeds on every save.
  def pasted?(legacy) = pasted(legacy).any?

  def pasted(legacy)
    return [] if legacy.empty?

    embedded = embedded_blob_ids
    legacy.reject { |_, blob_id| blob_id.in?(embedded) }.keys
  end

  # The budget is spent last, so a write another check refuses spends nothing.
  def refuse_before_writing(decided, legacy, by, copying, workspace)
    refused = refusals(decided, legacy)
    if refused.any? then refuse(refused)
    elsif copying > StoredFile::MAX_COPIES_PER_WRITE then refuse_copying_too_many
    elsif !room_for_copies?(decided, workspace) then refuse([ :storage_full ])
    elsif !StoredFile::NewFileBudget.spend(by, copying) then refuse([ :new_files_spent ])
    else return false
    end
    true
  end

  # A save that copies nothing always has room, so a workspace over its limit can still change its words.
  def room_for_copies?(decided, workspace)
    copied = decided.filter_map { |stored_file, verb| stored_file.id if verb == :copy }
    copied.empty? || workspace.storage_room_for?(bytes_to_copy(copied))
  end

  # A copy seals its source's original again, and those of the captions that go with it.
  def bytes_to_copy(ids)
    sources = StoredFile.where(id: ids).or(StoredFile.where(parent_id: ids, kind: "caption", state: "ready"))
    ActiveStorage::Blob.joins(:attachments).where(active_storage_attachments: { record_type: StoredFile.polymorphic_name, record_id: sources.select(:id), name: "original" }).sum(:byte_size)
  end

  def copy_count(decided) = decided.count { |_, verb| verb == :copy }

  # A savepoint that commits hands this to the transaction around it, so a save refused after this write (a blank title) still gives back.
  def give_back_on_rollback(transaction, copying, by)
    transaction.after_rollback { StoredFile::NewFileBudget.give_back(by, copying) } if copying.positive?
  end

  def refusals(decided, legacy) = (decided.values & REFUSED_BEFORE_WRITING) | (pasted?(legacy) ? [ :file_pasted ] : [])

  # Only the written field's own embeds: a blob from another of the holder's fields may reach a wider audience here.
  def embedded_blob_ids
    rich_texts = ActionText::RichText.where(record: self, name: written_field)
    ActiveStorage::Attachment.where(record_type: ActionText::RichText.polymorphic_name, record_id: rich_texts.select(:id), name: "embeds").pluck(:blob_id)
  end

  # The node stays on its blob until the file is ready, and the file counts as named in any state, so no save redoes its cleaning.
  def rehome_legacy_blobs(legacy)
    blobs_still_here(legacy).filter_map do |blob|
      StoredFile.rehome_blob!(blob, holder: self)
    rescue StoredFile::Rehoming::NotRehomable, ActiveRecord::RecordInvalid, ActiveStorage::FileNotFoundError
      nil
    end
  end

  # Read before the lock, a blob may since be purged: the re-homing job named its file, which this write would release.
  def blobs_still_here(legacy)
    blobs = ActiveStorage::Blob.where(id: legacy.values).to_a
    raise StoredFile::Holding::NotClaimable, "an older file was moved meanwhile" if blobs.size < legacy.values.uniq.size

    blobs
  end

  def stored_file_id(sgid) = model_id(sgid, StoredFile)

  # A form loaded before re-homing posts the blob's node, and the blob may be purged: its id is read from the sgid alone.
  def blob_id(sgid) = model_id(sgid, ActiveStorage::Blob)

  # Only a ready file takes the node, as in the re-homing job. Read only when a node names a blob, since it decrypts each file's details.
  def rehomed_files_for(blob_ids)
    return {} if blob_ids.empty?

    stored_files.where(state: "ready").to_h { |stored_file| [ stored_file.details.to_h["rehomed_from_blob_id"], stored_file ] }.slice(*blob_ids)
  end

  def model_id(sgid, model)
    global_id = SignedGlobalID.parse(sgid, for: ActionText::Attachable::LOCATOR_NAME)
    global_id.model_id.to_i if global_id&.model_name == model.name
  end

  def decision(stored_file, by:, workspace:)
    if stored_file.nil? then :drop
    elsif held?(stored_file) then stored_file_in_rich_text?(stored_file) ? :keep : :file_not_visible
    elsif stored_file.workspace_id != workspace.id then :file_from_another_workspace
    elsif stored_file.holder_id.nil? then claimable?(stored_file, by) ? :claim : :drop
    else copy_decision(stored_file, by)
    end
  end

  # What the writer can't see is settled before the holder is asked, so no override reaches it, or a hidden cover.
  # Asked before the original is checked, so someone who may not copy never learns it was removed.
  def copy_decision(stored_file, by)
    if stored_file.parent_id || !visible_through_holder?(stored_file, by) then :file_not_visible
    elsif !stored_file.holder.try(:stored_file_copyable_by?, by, stored_file) then :file_not_copyable
    elsif stored_file.original_removed? then :file_original_removed
    else :copy
    end
  end

  # A holder may be gone, or a model that never included HoldsFiles.
  def visible_through_holder?(stored_file, by) = stored_file.holder.respond_to?(:stored_file_visible_to?) && stored_file.visible_to?(by)

  # Only a stale draft or a forged sgid names someone else's unclaimed upload, so it goes without a word.
  def claimable?(stored_file, by) = stored_file.state == "waiting" && stored_file.uploader_id == by.id

  def refuse(reasons) = tap { reasons.each { |reason| errors.add(written_field, reason) } }

  def refuse_copying_too_many = tap { errors.add(written_field, :too_many_copies, count: StoredFile::MAX_COPIES_PER_WRITE) }

  def written_field
    rich_text_with_files or raise NotImplementedError, "#{self.class.name} includes WritesRichTextFiles but names no rich text: call writes_rich_text_files :field"
  end

  # Read from the saved field, not the attribute, so a posted body never vouches for itself.
  def saved_stored_file_ids
    body = written_rich_text_class.find_by(record: self, name: written_field)&.body
    body ? body.fragment.find_all(ActionText::Attachment.tag_name).filter_map { |node| stored_file_id(node["sgid"]) } : []
  end

  # An encrypted field has a class of its own, and plain ActionText::RichText reads its body as ciphertext.
  def written_rich_text_class = self.class.reflect_on_association(:"rich_text_#{written_field}")&.klass || ActionText::RichText

  def held?(stored_file) = stored_file.holder_type == self.class.polymorphic_name && stored_file.holder_id == id

  def strip(node) = NODE_ATTRIBUTES_STRIPPED.each { |name| node.remove_attribute(name) }
end
