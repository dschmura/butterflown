require "rails_helper"

# Without an id: a dialog gets a new one on each render, so a refreshing page swaps it for a closed one.
# See /docs/developer/form-drafts.
RSpec.describe "Code smell: dialogs keep their id" do
  def dialog_partials = %w[shared/confirm_dialog shared/modal]
  def dialog_components = %w[dialog sheet drawer]

  def sources
    Dir[Rails.root.join("app/**/*.{erb,rb}")].sort.to_h { |file| [ Pathname(file).relative_path_from(Rails.root).to_s, File.read(file) ] }
  end

  def ruby_in(path, source)
    path.end_with?(".erb") ? ActionView::Template::Handlers::ERB::Erubi.new(source).src : source
  end

  def calls_under(node)
    pending = [ node ]
    found = []
    while (node = pending.pop)
      found << node if node.is_a?(Prism::CallNode)
      pending.concat(node.compact_child_nodes)
    end
    found
  end

  def options_of(hash) = hash.elements.grep(Prism::AssocNode).to_h { |pair| [ pair.key.slice.delete(":\"'"), pair.value ] }

  def literal_hash?(node) = node.is_a?(Prism::KeywordHashNode) || node.is_a?(Prism::HashNode)

  def text?(node) = node.is_a?(Prism::SymbolNode) || node.is_a?(Prism::StringNode)

  def dialog_class?(node) = node && dialog_components.any? { |name| node.slice.delete_prefix("::") == "UI::#{name.camelize}Component" }

  def random?(node) = calls_under(node).any? { |call| call.receiver&.slice == "SecureRandom" || %i[rand object_id].include?(call.name) }

  def dialog?(call, name, options)
    return dialog_class?(call.receiver) if call.name == :new
    return dialog_components.include?(name.unescaped) if call.name == :ui && text?(name)

    named = [ options["partial"], options["layout"] ]
    named << name if call.name == :render
    named.grep(Prism::StringNode).map(&:unescaped).intersect?(dialog_partials)
  end

  # What is passed as one value, such as `opts` or `**opts`, can't be read here, so it counts as having an id.
  def lacks_an_id?(call, options)
    arguments = call.arguments&.arguments.to_a
    passed = options["locals"] || (call.name == :new ? arguments : arguments.drop(1)).last
    return passed.nil? unless literal_hash?(passed)
    return false if passed.elements.grep(Prism::AssocSplatNode).any?

    id = options_of(passed)["id"]
    id.nil? || id.is_a?(Prism::NilNode) || (id.is_a?(Prism::StringNode) && id.unescaped.empty?) || random?(id)
  end

  def dialog_calls(files)
    files.flat_map do |path, source|
      calls_under(Prism.parse(ruby_in(path, source)).value).filter_map do |call|
        arguments = call.arguments&.arguments.to_a
        hash = arguments.find { |argument| literal_hash?(argument) }
        options = hash ? options_of(hash) : {}
        next unless dialog?(call, arguments.first, options)

        { site: "#{path}:#{call.location.start_line}", without_an_id: lacks_an_id?(call, options) }
      end
    end
  end

  def without_an_id(files) = dialog_calls(files).select { |call| call[:without_an_id] }.pluck(:site)

  it "recognises a dialog without an id in each way it can be rendered" do
    planted = {
      "a.html.erb" => %(<%= render "shared/confirm_dialog",\n  title: "Remove?" %>),
      "b.html.erb" => %(<%= render "shared/modal", title: "Edit", id: nil do %>id: "in the text"<% end %>),
      "c.turbo_stream.erb" => %(<%= turbo_stream.append("x") { render partial: "shared/modal", locals: { title: "Edit" } } %>),
      "d.rb" => %(def dialog = render("shared/modal", title: "Edit")),
      "e.html.erb" => %(<%= render layout: "shared/modal", locals: { title: "Edit" } do %>Text<% end %>),
      "f.turbo_stream.erb" => %(<%= turbo_stream.append "list", partial: "shared/modal", locals: { title: "Edit" } %>),
      "g.html.erb" => %(<%= ui :dialog, title: "Edit" %>),
      "h.html.erb" => %(<%= render "shared/modal", title: "Edit", id: "" %>),
      "q.html.erb" => %(<%= render UI::DialogComponent.new(title: "Edit") do %>Text<% end %>),
      "r.html.erb" => %(<%= render UI::SheetComponent.new(title: "Edit", side: :left) %>),
      "s.rb" => %(def panel = render(::UI::DrawerComponent.new(title: "Edit"))),
      "t.html.erb" => %(<%= ui "dialog", title: "Edit" %>),
      "u.html.erb" => %q(<%= render "shared/modal", title: "Edit", id: "edit-#{SecureRandom.hex(4)}" %>),
      "v.html.erb" => %q(<%= render UI::DialogComponent.new(title: "Edit", id: "edit-#{object_id}") %>),
      "w.html.erb" => %(<%= ui :sheet, title: "Edit", id: "edit-" + rand(99).to_s %>)
    }
    with_an_id = {
      "i.html.erb" => %(<%= render "shared/modal", title: "Edit", id: dom_id(record, :edit) do %>Text<% end %>),
      "j.html.erb" => %(<%= render partial: "shared/modal", locals: { id: "edit", title: "Edit" } %>),
      "k.html.erb" => %(<%= render "shared/toasts" %><%# render "shared/modal", title: "Edit" %>),
      "l.html.erb" => %(<%= render partial: "shared/modal", locals: { title: "Edit" }.merge(id: "edit") %>),
      "m.html.erb" => %(<%= render partial: "shared/modal", locals: options %>),
      "n.html.erb" => %(<%= render "shared/modal", options %>),
      "o.html.erb" => %(<%= render "shared/modal", title: "Edit", **options %>),
      "p.html.erb" => %(<%= ui :dialog, id: "edit", title: "Edit" %><%= ui :button, "Edit" %>),
      "x.html.erb" => %(<%= render UI::DialogComponent.new(title: "Edit", id: dom_id(record, :edit)) %><%= render UI::ButtonComponent.new("Edit") %>),
      "y.html.erb" => %(<%= render UI::SheetComponent.new(**options) %>)
    }

    expect(without_an_id(planted.merge(with_an_id))).to eq(%w[a.html.erb:1 b.html.erb:1 c.turbo_stream.erb:1 d.rb:1 e.html.erb:1
      f.turbo_stream.erb:1 g.html.erb:1 h.html.erb:1 q.html.erb:1 r.html.erb:1 s.rb:1 t.html.erb:1 u.html.erb:1 v.html.erb:1 w.html.erb:1])
  end

  it "gives every dialog an id" do
    files = sources

    expect(dialog_calls(files)).not_to be_empty
    expect(without_an_id(files)).to be_empty, <<~MESSAGE
      These dialogs have no id, or a random one, so one that is open closes if its page refreshes itself:

        #{without_an_id(files).join("\n  ")}

      Pass the dialog an id that stays the same on every render:

        id: "archive-project"            for a dialog the page has once
        id: dom_id(record, :remove)      for a dialog in a list
    MESSAGE
  end
end
