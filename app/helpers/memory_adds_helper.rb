# What the button under a memory's writing offers: only what the community takes. See /docs/developer/screens.
module MemoryAddsHelper
  Offer = Data.define(:label, :hint, :data)

  def memory_adds(workspace)
    [
      Offer.new(t("workspaces.memories.form.add.photos"), file_limits_said(workspace), { action: "memory-form#choosePhotos" }),
      (Offer.new(t("workspaces.memories.form.add.own"), t("workspaces.memories.form.add.own_hint"), { action: "memory-form#chooseOwn" }) if photos_to_choose_from?),
      Offer.new(t("workspaces.memories.form.add.link"), t("workspaces.memories.form.add.link_hint"), { action: "memory-add#askForLink" })
    ].compact
  end

  private

  def file_limits_said(workspace)
    limits = RichTextUploadsController.editor_limits(workspace)
    video = video_limits_for(Current.user, workspace)
    [
      t("workspaces.memories.form.add.photos_hint", count: Memory::Composing::PHOTOS_AT_A_TIME),
      (t("workspaces.memories.form.add.video_hint", minutes: video[:seconds] / 60, size: number_to_human_size(video[:size])) if limits[:video].positive?),
      (t("workspaces.memories.form.add.audio_hint", minutes: workspace.file_limit(:audio, :seconds) / 60, size: number_to_human_size(limits[:audio])) if limits[:audio].positive?),
      (t("workspaces.memories.form.add.pdf_hint", size: number_to_human_size(limits[:pdf])) if limits[:pdf].positive?)
    ].compact.to_sentence
  end
end
