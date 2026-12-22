# frozen_string_literal: true

require "rails_helper"

RSpec.describe VendoredComponents do
  # A throwaway app root holding one component file with the given class comment.
  def with_component(name, comment)
    Dir.mktmpdir do |dir|
      file = Pathname(dir).join("app/components/ui/#{name}_component.rb")
      file.dirname.mkpath
      file.write("module UI\n#{comment}  class Example\n  end\nend\n")
      yield Pathname(dir)
    end
  end

  # The wrap after "in the" is how the vendored headers break the sentence.
  def pointer
    "  # Shows a price.\n  # Usage: docs/components/price_tag.md in the\n  # modelrails_ui gem; live examples in Lookbook.\n"
  end

  it "counts a component the pinned gem has a template for, sub-components included" do
    expect(described_class.vendored?("kbd")).to be(true)
    expect(described_class.vendored?("card_title")).to be(true)
  end

  it "counts a component whose header points at a gem doc, though the gem has no template" do
    with_component("price_tag", pointer) do |root|
      expect(described_class.vendored?("price_tag", root: root)).to be(true)
      expect(described_class.own?("price_tag", root: root)).to be(false)
    end
  end

  it "counts a component with an ordinary comment as the app's own" do
    with_component("price_tag", "  # Shows a price.\n") do |root|
      expect(described_class.vendored?("price_tag", root: root)).to be(false)
      expect(described_class.own?("price_tag", root: root)).to be(true)
    end
  end

  # The form_builder and form_draft previews ship from the gem with no component file.
  it "does not call a name with no component file the app's own" do
    expect(described_class.own?("form_draft")).to be(false)
  end
end
