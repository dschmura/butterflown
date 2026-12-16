require "rails_helper"

RSpec.describe RichTextImage do
  include ActiveJob::TestHelper
  include StoredFileFixtures

  def with_editor_address(callable)
    before = described_class.editor_address
    described_class.editor_address = callable
    yield
  ensure
    described_class.editor_address = before
  end

  def older_blob(content_type: "image/jpeg", filename: "chart.jpg")
    ActiveStorage::Blob.create_and_upload!(io: StringIO.new(fixture_bytes("gps.jpg")), filename:, content_type:, identify: false)
  end

  def document_embedding(blob, url: nil)
    document = create(:resource, project: create(:project), resourceable: create(:document)).resourceable
    document.update!(body: older_node(blob, url:))
    document
  end

  def older_node(blob, url: nil)
    ActionText::Attachment.from_attachable(blob, caption: "Budget").node.tap { |node| node["url"] = url if url }.to_html
  end

  def node_in(html) = Nokogiri::HTML5.fragment(html).at_css("action-text-attachment")

  def editor_url(document) = node_in(document.reload.body.to_editor_html)["url"]

  def stored_html(document) = document.reload.body.body.to_html

  describe ".editor_address" do
    it "is unset by default, so the editor gets the stripping representation" do
      blob = older_blob

      url = editor_url(document_embedding(blob))

      expect(described_class.editor_address).to be_nil
      expect(url).to eq(described_class.path(blob, [ 1024, 768 ]))
    end

    it "gives the editor the address the callable answers for the blob" do
      blob = older_blob
      document = document_embedding(blob)

      url = with_editor_address(->(asked) { "/community/files/#{asked.id}" }) { editor_url(document) }

      expect(url).to eq("/community/files/#{blob.id}")
    end

    [ nil, "", "  " ].each do |answer|
      it "keeps the stock address when the callable answers #{answer.inspect}" do
        blob = older_blob
        document = document_embedding(blob)

        url = with_editor_address(->(_blob) { answer }) { editor_url(document) }

        expect(url).to eq(described_class.path(blob, [ 1024, 768 ]))
      end
    end

    it "is never asked about a blob that is not an image, whose node is as it was" do
      asked = []
      document = document_embedding(older_blob(content_type: "application/pdf", filename: "report.pdf"))
      before = document.reload.body.to_editor_html

      after = with_editor_address(->(blob) { asked << blob and "/community/files/1" }) { document.reload.body.to_editor_html }

      expect(asked).to be_empty
      expect(after).to eq(before)
    end

    it "leaves what readers get, and the stored body, as they were" do
      blob = older_blob
      document = document_embedding(blob)
      read = document.reload.body.to_s
      stored = stored_html(document)

      with_editor_address(->(_blob) { "/community/files/1" }) do
        editor_url(document)

        expect(document.reload.body.to_s).to eq(read)
        expect(stored_html(document)).to eq(stored)
      end
      expect(read).to include(described_class.path(blob, [ 1024, 768 ]))
    end

    it "lets the callable's error through, leaving the stored body as it was" do
      document = document_embedding(older_blob)
      stored = stored_html(document)

      with_editor_address(->(_blob) { raise KeyError, "no such file" }) do
        expect { document.reload.body.to_editor_html }.to raise_error(KeyError, "no such file")
      end

      expect(stored_html(document)).to eq(stored)
    end

    it "is not stored when the writer saves what the editor was given" do
      blob = older_blob
      document = document_embedding(blob, url: described_class.path(blob, [ 1024, 768 ]))
      project = document.resource.project
      stored = stored_html(document)

      with_editor_address(->(_blob) { "/community/files/1" }) do
        posted = document.reload.body.to_editor_html
        expect(node_in(posted)["url"]).to eq("/community/files/1")
        document.write(posted, by: project.created_by, workspace: project.workspace)
      end

      expect(document.errors).to be_empty
      expect(node_in(stored_html(document))["url"]).to eq(node_in(stored)["url"])
      expect(stored_html(document)).not_to include("/community/files/1")
    end

    it "adds no address to a node saved without one, nor changes a PDF's" do
      blobs = [ older_blob, older_blob(content_type: "application/pdf", filename: "report.pdf") ]
      image, pdf = blobs.map { |blob| ActionText::Attachment.from_attachable(blob).node }
      image.remove_attribute("url")
      pdf["url"] = "/older/report.pdf"
      document = document_embedding(blobs.first)
      document.update!(body: "#{image.to_html}#{pdf.to_html}")
      project = document.resource.project

      with_editor_address(->(_blob) { "/community/files/1" }) do
        document.write("#{image.to_html}#{pdf.to_html}", by: project.created_by, workspace: project.workspace)
      end

      expect(document.errors).to be_empty
      expect(stored_nodes(document).map { |node| node["url"] }).to eq([ nil, "/older/report.pdf" ])
    end
  end
end
