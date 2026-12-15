# frozen_string_literal: true

require "rails_helper"

# Lexxy 1.0 authors alt apart from the caption and Action Text exposes it as Attachment#alt.
RSpec.describe "active_storage/blobs/_blob.html.erb", type: :view do
  def image_attachment(alt:, caption: nil)
    attachment = Struct.new(:alt, :caption, keyword_init: true) do
      def filename = ActiveStorage::Filename.new("canoe.png")
      def byte_size = 2048
      def representable? = true
      def variable? = true
      def signed_id = "signed"
      def metadata = {}
    end
    attachment.new(alt:, caption:)
  end

  def render_blob(alt:, caption: nil)
    render partial: "active_storage/blobs/blob", locals: { blob: image_attachment(alt:, caption:) }
    Capybara.string(rendered)
  end

  it "uses the author's alternative text when there is one" do
    figure = render_blob(alt: "A red canoe on a still lake")

    expect(figure).to have_css("img[alt='A red canoe on a still lake']")
  end

  it "never names the file under an undescribed image" do
    figure = render_blob(alt: nil)

    expect(figure).to have_css("img[alt='']")
    expect(figure).to have_no_css("figcaption")
    expect(figure).to have_no_text("canoe.png")
  end

  it "keeps the caption a writer gave the image" do
    figure = render_blob(alt: nil, caption: "Low tide")

    expect(figure).to have_css("figcaption", text: "Low tide", count: 1)
  end

  it "treats a blank description as no description" do
    figure = render_blob(alt: "  ")

    expect(figure).to have_css("img[alt='']")
  end
end
