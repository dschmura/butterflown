# What the button under a memory's writing offers: only what the community takes. See /docs/developer/screens.
module MemoryAddsHelper
  Offer = Data.define(:label, :hint, :data)

  def memory_adds(workspace)
    limits = RichTextUploadsController.editor_limits(workspace)
    video = video_limits_for(Current.user, workspace)
    size = ->(kind) { number_to_human_size(kind == :video ? video[:size] : limits[kind]) }
    minutes = ->(kind) { (kind == :video ? video[:seconds] : workspace.file_limit(kind, :seconds)) / 60 }
    [
      Offer.new(t("workspaces.memories.form.add.photos"), t("workspaces.memories.form.add.photos_hint", count: Memory::Composing::PHOTOS_AT_A_TIME),
                { action: "memory-form#choosePhotos", memory_form_target: "photosItem" }),
      (Offer.new(t("workspaces.memories.form.add.own"), t("workspaces.memories.form.add.own_hint"), { action: "memory-form#chooseOwn" }) if photos_to_choose_from?),
      (into_the_words("video/*", t("workspaces.memories.form.add.video"),
                      t("workspaces.memories.form.add.recording_hint", minutes: minutes[:video], size: size[:video])) if limits[:video].positive?),
      (into_the_words("audio/*", t("workspaces.memories.form.add.audio"),
                      t("workspaces.memories.form.add.recording_hint", minutes: minutes[:audio], size: size[:audio])) if limits[:audio].positive?),
      (into_the_words("application/pdf", t("workspaces.memories.form.add.pdf"),
                      t("workspaces.memories.form.add.pdf_hint", size: size[:pdf])) if limits[:pdf].positive?),
      Offer.new(t("workspaces.memories.form.add.link"), t("workspaces.memories.form.add.link_hint"), { action: "memory-add#askForLink" })
    ].compact
  end

  private

  def into_the_words(accept, label, hint) = Offer.new(label, hint, { action: "memory-add#choose", memory_add_accept_param: accept })
end
