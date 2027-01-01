# Words written as encrypted rich text, holding only the images, PDFs, audio and video their writer uploaded through the
# community's route. A written part's and a comment's. See /docs/developer/memories.
module WrittenWords
  extend ActiveSupport::Concern
  include WritesRichTextFiles

  AUDIO_TYPES = %w[audio/mpeg audio/mp4 audio/x-m4a audio/aac audio/wav audio/x-wav audio/ogg audio/webm audio/flac].freeze
  FILE_TYPES = (ApplicationRecord::IMAGE_CONTENT_TYPES + %w[application/pdf] + AUDIO_TYPES).freeze
  # On a file from before stored files: who uploaded it, set by the upload route alone.
  UPLOADED_BY = "word_upload_by".freeze
  # The content type of a marker, which places a photo or file of the same memory in the words by naming it.
  MARKER = "application/vnd.butterflown.part".freeze
  # Before the key of a photo or file sent with the words, in place of the id it has yet to get.
  NEW_PART = "new-".freeze
  REFUSED = "img, picture, figure, video, audio, iframe, object, embed, svg".freeze

  # A file from before stored files that the community's upload route made, of a type the words take, whose upload finished.
  def self.uploaded_for_words?(blob)
    blob.is_a?(ActiveStorage::Blob) && blob.metadata[UPLOADED_BY].present? && FILE_TYPES.include?(blob.content_type) &&
      blob.service.exist?(blob.key)
  end

  # Plain text as words: paragraphs on blank lines, a single newline kept as a line break, everything escaped.
  def self.from_plain(text) = text.split(/\n{2,}/).map { |paragraph| "<p>#{ERB::Util.html_escape(paragraph).gsub("\n", '<br>')}</p>" }.join

  # Refused as they are assigned: Action Text reads an attached blob's file while it validates, before a
  # refusal there could stop it.
  module Assigning
    def words=(html)
      fragment = Nokogiri::HTML5.fragment(html.to_s)
      markers, files = fragment.css(ActionText::Attachment.tag_name).partition { |node| marker?(node) }
      settle_markers(markers)
      refused = fragment.css(REFUSED).to_a + files_not_for_words(files)
      @words_held_attachment = refused.any?
      @words_written = true
      refused.each(&:remove)
      # One part has words among several photos sent with it: read for it alone.
      ActiveRecord::Associations::Preloader.new(records: [ self ], associations: :rich_text_words).call if persisted?
      super(fragment.to_html)
    end
  end

  # Outside RichTextImage::EditorUrl, which hands the editor each image at a stock route: a file in the words keeps its
  # community's address, since the stock routes refuse it.
  module EditorUrl
    def to_editor_attachment!
      address = node["url"]
      super.tap do
        node["url"] = address if attachable.is_a?(ActiveStorage::Blob) && attachable.metadata[UPLOADED_BY].present?
        # The editor drops one with nothing to show; the form draws it.
        node["content"] = "…" if node["sgid"].to_s.start_with?(NEW_PART)
      end
    end
  end

  included do
    has_rich_text :words, encrypted: true
    writes_rich_text_files :words
    prepend Assigning

    validate :word_files_allowed, if: :word_files_unsettled?
    after_save :take_up_word_files, if: :word_files_unsettled?
  end

  class_methods do
    def in_community(workspace) = joins(:memory).where(memories: { workspace_id: workspace.id })
  end

  # The words are all it holds files for, so every file it holds is theirs, one whose node still names its older blob included.
  def stored_file_in_rich_text?(_stored_file) = true

  # Whoever sees the words, or an admin with an open item about them to review.
  def stored_file_visible_to?(user, _stored_file)
    return false unless words_workspace&.opens_for?(user)

    self.class.visible_to(user).exists?(id) || reviewable_by?(user)
  end

  # As for a photo's original: not while moderation hides what it is in.
  def stored_file_original_for?(user, stored_file) = super && hidden_at.nil?

  def stored_file_copyable_by?(user, stored_file) = user == stored_file.uploader

  def rehoming_workspace = words_workspace

  def rehoming_neighbours(workspace) = [ MemoryResource.unscoped.in_community(workspace), Comment.unscoped.in_community(workspace) ]

  def rehomed_uploader(blob) = User.find_by(id: blob.metadata[UPLOADED_BY])

  # The words alone, for excerpts: Action Text's plain text would name each file, and a file's name could name an
  # anonymous author.
  def plain_words
    fragment = Nokogiri::HTML5.fragment(words.body&.to_html.to_s)
    fragment.css(ActionText::Attachment.tag_name).each(&:remove)
    ActionText::Content.new(fragment.to_html).to_plain_text
  end

  # What kinds of file the words hold, in order, read from the words alone.
  def word_file_kinds
    word_file_nodes.map { |node| node["content-type"] == "application/pdf" ? "pdf" : node["content-type"].to_s[/\A(audio|image|video)\//, 1] }.compact
  end

  # What the words say of each stored file in them, by its id, read from the words alone.
  def word_file_descriptions
    word_file_nodes.to_h { |node| [ stored_file_id(node["sgid"]), { alt: node["alt"].presence, caption: node["caption"].presence } ] }.except(nil)
  end

  private

  # Those it may not are already gone, as the words were assigned.
  def places_parts? = true

  # Found by id: several parts are read together, and only the one with files asks for its writer.
  def words_writer = User.find_by(id: words_writer_id)

  def words_workspace = memory&.workspace

  def word_files_unsettled? = @words_written && !@taking_up_word_files && words_writer_id.present? && words_workspace.present?

  # Before the save, so what can be refused then is refused beside the form's other errors.
  def word_files_allowed
    return if word_file_nodes.empty?

    named, = stored_files_and_blobs_named(word_file_nodes)
    refuse(refusals(decide(named.values.uniq, by: words_writer, workspace: words_workspace), {}))
  end

  # Once the record is saved, since a file is claimed for a holder with an id; `write` saves it again, which takes up nothing.
  # A refusal only `write` can find undoes the save it came in, and stays on this record for its form.
  def take_up_word_files
    @taking_up_word_files = true
    write(words.body.to_html, by: words_writer, workspace: words_workspace) if word_file_nodes.any? || stored_files.any?
    raise ActiveRecord::RecordInvalid, self if errors.any?

    @words_written = false
  ensure
    @taking_up_word_files = false
  end

  # The words as HTML, once the block has changed the node of each stored file they name; the words themselves stay.
  def words_changing_files(&block)
    fragment = ActionText::Fragment.wrap(words.body.to_html)
    named, = stored_files_and_blobs_named(fragment.find_all(ActionText::Attachment.tag_name))
    named.each(&block)
    fragment.to_html
  end

  def word_file_nodes = attachment_nodes.reject { |node| marker?(node) }

  def attachment_nodes = words.body ? words.body.fragment.find_all(ActionText::Attachment.tag_name) : []

  def marker?(node) = node["content-type"] == MARKER

  # Read from the marker alone, so naming a part since removed is no error.
  def part_named(marker) = model_id(marker["sgid"], MemoryResource)

  # One that names nothing they may place goes without a word, since it may have been removed; a comment places nothing.
  def settle_markers(markers)
    kept = try(:markers_to_keep, markers).to_a
    (markers - kept).each(&:remove)
    kept.each do |marker|
      marker.remove_attribute("content")
      set_between_paragraphs(marker) if marker.parent.name == "p"
    end
  end

  # The editor leaves one inside the paragraph it was put in, with whatever is typed after it.
  def set_between_paragraphs(marker)
    before = marker.parent
    after = before.dup(0)
    marker.xpath("following-sibling::node()").each { |node| after.add_child(node) }
    before.add_next_sibling(marker)
    marker.add_next_sibling(after)
    [ before, after ].each { |half| half.remove if half.text.blank? && half.css(ActionText::Attachment.tag_name).none? }
  end

  # Only the writer's own, wherever it is copied from: a file is never moved into someone else's words.
  def copy_decision(stored_file, by)
    decided = super
    decided == :copy && stored_file.uploader_id != by.id ? :file_not_copyable : decided
  end

  # An older file is refused by whose it is (words_hold_no_attachments), not by where it was pasted from.
  def pasted(_legacy) = []

  # A stored file is settled as the words are saved; an older one must be a finished upload the community's route made.
  def files_not_for_words(nodes)
    return [] if nodes.empty?

    named, = stored_files_and_blobs_named(nodes)
    older = nodes.reject { |node| named.key?(node) }.index_with { |node| blob_id(node["sgid"]) }
    uploads = ActiveStorage::Blob.where(id: older.values.compact).select { |blob| WrittenWords.uploaded_for_words?(blob) }.map(&:id)
    older.reject { |_, id| uploads.include?(id) }.keys
  end

  # Only the writer's own uploads, of those from before stored files.
  def words_hold_no_attachments
    others = words.body&.attachables.to_a.any? do |file|
      next if file.is_a?(StoredFile) || file.is_a?(MemoryResource) || file.is_a?(ActionText::Attachables::MissingAttachable)

      !file.is_a?(ActiveStorage::Blob) || file.metadata[UPLOADED_BY] != words_writer_id
    end
    errors.add(:words, :attachment) if @words_held_attachment || others
  end

  def words_present
    errors.add(:words, :blank) if words.blank?
  end
end
