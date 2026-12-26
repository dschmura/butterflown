# frozen_string_literal: true

require "rails_helper"

RSpec.describe UIHelper, type: :helper do
  it "renders the named UI:: component, forwarding positional + keyword args" do
    rendered = nil
    allow(helper).to receive(:render) { |component| rendered = component }
    helper.ui(:button, "Save", variant: :solid, tone: :primary)
    expect(rendered).to be_a(UI::ButtonComponent)
  end

  it "camelizes multi-word names (file_input -> UI::FileInputComponent)" do
    rendered = nil
    allow(helper).to receive(:render) { |component| rendered = component }
    helper.ui(:file_input, name: "user[avatar]")
    expect(rendered).to be_a(UI::FileInputComponent)
  end

  it "raises NameError on an unknown component name, saying where to look" do
    expect { helper.ui(:totally_not_a_component) }.to raise_error(NameError) { |error|
      expect(error.message).to include("There is no UI::TotallyNotAComponentComponent.",
        "bin/rails g modelrails_ui:list", '"When a component is missing"', "/docs/developer/components")
    }
  end

  it "lets a NameError from a component's own code surface unchanged" do
    stub_const("UI::ExplodingComponent", Class.new { def initialize = Missing })

    expect { helper.ui(:exploding) }.to raise_error(NameError, /uninitialized constant.*Missing/)
  end

  it "lets a NameError raised while a component file loads surface unchanged" do
    Tempfile.create([ "broken_component", ".rb" ]) do |file|
      file.write("module UI\n  class BrokenComponent < Missing\n  end\nend\n")
      file.close
      UI.autoload(:BrokenComponent, file.path)

      expect { helper.ui(:broken) }.to raise_error(NameError, /uninitialized constant UI::Missing/)
    ensure
      UI.module_eval { remove_const(:BrokenComponent) }
    end
  end
end
