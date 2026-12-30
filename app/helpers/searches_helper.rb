module SearchesHelper
  # The line a search found, saying where it is from when it isn't the memory's own words, with what matched marked.
  def found_line(line, query)
    excerpt = line.around(query)
    from = tag.span(t("workspaces.searches.memory.from.#{line.from}"), class: "font-medium text-text-heading") unless line.from == :words
    match = tag.mark(excerpt.match, class: "rounded-sm bg-warning-surface px-0.5 text-warning") if excerpt.match.present?
    safe_join([ from, (" " if from), excerpt.before, match, excerpt.after ])
  end
end
