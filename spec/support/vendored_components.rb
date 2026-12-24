# frozen_string_literal: true

# Tells a component copied from the modelrails_ui gem from one this app wrote.
module VendoredComponents
  module_function

  # Bundler resolves the development-only gem without loading it.
  def gem_root
    Pathname(Bundler.definition.specs.find { |s| s.name == "modelrails_ui" }.full_gem_path)
  end

  # The header counts too, so a template the gem drops or renames is not silently exempt.
  def vendored?(name, root: Rails.root)
    template?(name) || header_pointer?(root.join("app/components/ui/#{name}_component.rb"))
  end

  def own?(name, root: Rails.root)
    root.join("app/components/ui/#{name}_component.rb").exist? && !vendored?(name, root: root)
  end

  # Searched by file name: sub-components such as card_title sit in their parent's directory.
  def template?(name)
    gem_root.glob("lib/generators/modelrails_ui/add/templates/*/#{name}_component.rb.tt").any?
  end

  # Comment lines are joined first, since the sentence wraps across them.
  def header_pointer?(file)
    return false unless file.exist?

    comments = file.readlines.grep(/\A\s*#/).map { |line| line.sub(/\A\s*#/, "").strip }.join(" ")
    comments.match?(%r{docs/components/\w+\.md in the modelrails_ui gem})
  end
end
