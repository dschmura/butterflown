module FoldsHelper
  # Goes straight inside a <summary>, and turns over with the <details> it belongs to, however they nest.
  def fold_chevron
    icon :chevron_down, size: :sm, class: "shrink-0 text-text-muted motion-safe:transition-transform [details[open]>summary>&]:rotate-180"
  end
end
