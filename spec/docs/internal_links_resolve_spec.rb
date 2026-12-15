# frozen_string_literal: true

require "rails_helper"

# A moved or renamed doc fails here until every link to it is fixed in the same change.
RSpec.describe "links to docs pages" do
  def doc_page_names = Rails.root.glob("app/docs/{user,developer}/*.md").to_set { |path| "#{path.parent.basename}/#{path.basename('.md')}" }

  def files_citing_docs
    tracked_files.grep_v(%r{\A(spec|changelog\.d)/|\ACHANGELOG\.md\z})
      .map { |path| Rails.root.join(path) }.select { |path| path.file? && !path.binread.include?("\0") }
  end

  it "point at a page that exists, wherever the app cites a /docs/ path" do
    pages = doc_page_names
    broken = files_citing_docs.flat_map do |file|
      file.read.scan(%r{/docs/((?:user|developer)/[a-z0-9_-]+)(?![A-Za-z0-9_-])}).flatten
        .reject { |slug| pages.include?(slug) }
        .map { |slug| "#{file.relative_path_from(Rails.root)}: /docs/#{slug}" }
    end

    expect(broken).to be_empty, "links to missing docs pages:\n  #{broken.uniq.join("\n  ")}"
  end

  it "point at a page in the same guide, for a doc's relative links" do
    pages = doc_page_names
    broken = Rails.root.glob("app/docs/{user,developer}/*.md").flat_map do |file|
      guide = file.parent.basename.to_s
      file.read.scan(%r{\]\(([a-z0-9_-]+)(?:#[^)]*)?\)}).flatten
        .reject { |slug| pages.include?("#{guide}/#{slug}") }
        .map { |slug| "#{file.relative_path_from(Rails.root)}: (#{slug})" }
    end

    expect(broken).to be_empty, "relative links to missing docs pages:\n  #{broken.uniq.join("\n  ")}"
  end

  def doc_files = Rails.root.glob("app/docs/{user,developer}/*.md")

  def ids_on(page)
    source = Rails.root.join("app/docs/#{page}.md").read.sub(/\A---\n.*?\n---\n/m, "")
    Nokogiri::HTML5.fragment(Markdowndocs::MarkdownRenderer.render(source)).css("[id]").to_set { |node| node["id"] }
  end

  def anchored_links
    absolute = files_citing_docs.flat_map do |file|
      file.read.scan(%r{/docs/((?:user|developer)/[a-z0-9_-]+)#([A-Za-z0-9_-]+)}).map { |page, anchor| [ file, page, anchor ] }
    end
    relative = doc_files.flat_map do |file|
      guide = file.parent.basename.to_s
      file.read.scan(/\]\(([a-z0-9_-]*)#([A-Za-z0-9_-]+)\)/).map do |slug, anchor|
        [ file, "#{guide}/#{slug.presence || file.basename('.md')}", anchor ]
      end
    end
    absolute + relative
  end

  it "point at a heading on the page, for a link with a #section" do
    pages = doc_page_names
    ids = Hash.new { |cache, page| cache[page] = ids_on(page) }
    broken = anchored_links.select { |_file, page, anchor| pages.include?(page) && !ids[page].include?(anchor) }
      .map { |file, page, anchor| "#{file.relative_path_from(Rails.root)}: #{page}##{anchor}" }

    expect(broken).to be_empty, "links to a missing section:\n  #{broken.uniq.join("\n  ")}"
  end

  it "sees the links it checks" do
    expect(files_citing_docs.sum { |file| file.read.scan(%r{/docs/(?:user|developer)/}).size }).to be > 100
  end

  it "sees the section links it checks" do
    expect(anchored_links.size).to be > 200
  end
end
