require "rails_helper"

# A read that skips Memory.visible_to can leak a private memory; parsed, so a comment can't pass it.
# See /docs/developer/memory-visibility.
RSpec.describe "Code smell: memories are read through visible_to" do
  # ActionText: a memory's words are rich text, and a rich-text query by record finds them without their memory.
  constants = %i[Memory MemoryResource MemoryAccess Mention MemoryLink ActionText]
  calls = %i[memories accesses mentions own_resources own_parts]
  # Projects have resources too, so `resources` counts only on a receiver named for a memory.

  # The exit page is the other door, and describe_for takes memories already read; the rest read through visible_to.
  readers = %i[visible_to describe_for on_exit_page_of hidden_for reflections_for followable_by browse_for featuring]

  # Files that define the rule, or only build new memories. Reviewed; add with a reason.
  allowed = {
    "app/models/memory.rb" => "defines the model and its associations",
    "app/models/memory/visibility.rb" => "defines visible_to",
    "app/models/memory_access.rb" => "defines the model",
    "app/models/memory_resource.rb" => "defines the model",
    "app/models/memory_resource/mentioning.rb" => "declares the association and creates mentions",
    "app/models/memory_resource/visibility.rb" => "defines MemoryResource.visible_to",
    "app/models/flag.rb" => "routes, hides and brings back what was flagged; never shows",
    "app/models/memory/moderated.rb" => "declares the flag and reveal associations",
    "app/models/author_reveal.rb" => "checks which memory a moderation item is about; never shows one",
    "app/models/concerns/taggable.rb" => "finds the tagged memory's community to name the tag; never shows one",
    "app/models/memory/browsing.rb" => "browse_for reads through visible_to and adds only filters",
    "app/models/tagging.rb" => "checks a tagging's memory and author; its visible_to reads through Memory.visible_to",
    "app/models/comment.rb" => "reads its own memory to credit and place it; its visible_to reads through Memory.visible_to",
    "app/models/memory_resource/reflection.rb" => "reflections_for reads through MemoryResource.visible_to and adds only filters",
    "app/models/memory_resource/photo.rb" => "only opens the MemoryResource namespace; cleans a photo's upload",
    "app/models/concerns/cleans_photo_upload.rb" => "only names the cleaning and sealing kept in the MemoryResource namespace; reads no memory",
    "app/models/photo/places.rb" => "counts the parts a person's own photos are on, reads them through MemoryResource.visible_to, and memories' titles through describe_for",
    "app/views/photos/_add.html.erb" => "only names the size limit and file types kept in the MemoryResource namespace; reads no memory",
    "app/models/photo/uses.rb" => "gives the uses of its owner's photo the words they changed, where they could change them; never shows one",
    "app/models/memory_resource/words.rb" => "asks which photos and files the writer has on the same memory, for their words to place; never shows one",
    "app/models/memory_resource/chosen_photo.rb" => "asks only whether a memory being written has the photo already; never shows one",
    "app/models/photo/deletion.rb" => "takes its owner's photo off the memories it is on, for their delete; never shows one",
    "app/models/photo/small_copy.rb" => "only names the cleaning failures kept in the MemoryResource namespace; reads no memory",
    "app/models/photo.rb" => "only names the size limit and sealing kept in the MemoryResource namespace; reads no memory",
    "app/models/memory_resource/photo/cleaning.rb" => "only opens the MemoryResource namespace; cleans upload bytes",
    "app/models/memory/credit.rb" => "only opens the Memory namespace",
    "app/views/workspaces/memories/_photos.html.erb" => "the photos on the author's or the writer's own form, after its policy",
    "app/views/workspaces/memories/reflections/_form.html.erb" => "the writer's own parts on their form, after ReflectionPolicy",
    "app/views/workspaces/memories/_new_photo.html.erb" => "one new photo's fields on the author's own form",
    "app/views/workspaces/memories/_form.html.erb" => "the author's own form: their own parts, after MemoryPolicy#create? or #update?",
    "app/models/memory/reflecting.rb" => "the writer's own parts on a memory reached through visible_to, for their form; ReflectionPolicy guards it",
    "app/models/memory/composing.rb" => "the author's own resources and named people, for their form; MemoryPolicy#update? guards it",
    "app/models/memory/described.rb" => "defines describe_for: which descriptions to withhold, asking MemoryResource.visible_to",
    "app/models/memory/left_behind.rb" => "defines on_exit_page_of and the purge of private memories left behind",
    "app/models/memory/purging.rb" => "defines the purge of memories their author deleted; never shows",
    "app/jobs/memory/match_years_job.rb" => "puts every memory's year right, and shows no one anything",
    "app/jobs/deleted_memories_sweep_job.rb" => "calls the purge of memories their author deleted; never shows",
    "app/models/user/account_deletion.rb" => "deletes the departing author's own private memories; never shows",
    "app/jobs/left_behind_memories_sweep_job.rb" => "calls the purge of private memories left behind; never shows",
    "app/jobs/mention_lapse_sweep_job.rb" => "turns overdue pending mentions unnamed; never shows",
    "app/controllers/workspaces/word_files_controller.rb" => "finds the words holding a file, then serves it only through MemoryResource.visible_to or an open item's review",
    "app/controllers/concerns/refuses_memory_photo_blobs.rb" => "checks whether a blob is a memory photo, to refuse it; never shows",
    "app/controllers/workspaces/word_uploads_controller.rb" => "reads the words' upload rules; never reads a memory",
    "app/helpers/word_files_helper.rb" => "finds the community of words already shown, to address a file there; WordFilesController checks every request",
    "app/models/concerns/written_words.rb" => "takes up and refuses files in the writer's own words; its stored_file_visible_to? asks visible_to, or an open item's review",
    "app/models/membership/departure.rb" => "unnames pending mentions when someone goes; writes, never shows",
    "app/models/mention.rb" => "defines the model and Mention.visible_to",
    "app/models/workspace/memories.rb" => "declares the association and builds new memories",
    "app/models/memory_link.rb" => "defines the link: memory ids only, never shown without visible_to on both ends",
    "app/models/memory/linking.rb" => "reads link ids, and every memory at either end through visible_to",
    "app/models/embed.rb" => "an embed is an Action Text attachment; it reads no rich text and no memory",
    "app/models/settled_rich_text.rb" => "parses the HTML it is handed until it settles; reads no record",
    "app/controllers/workspaces/memories/links_controller.rb" => "finds a link on a memory read through visible_to, for MemoryLinkPolicy",
    "app/models/memory/who_was_there.rb" => "the author's own mentions on their own memory, for their form; MemoryPolicy#name_people? guards it",
    "app/models/memory/people.rb" => "reads a memory's parts through MemoryResource.visible_to and their mentions through Mention.visible_to",
    "app/controllers/workspaces/memories/mentions_controller.rb" => "reads the memory and its parts through visible_to, and mentions through Mention.visible_to",
    "app/controllers/mentions_controller.rb" => "reads the person's own mentions through Mention.of, which reads through MemoryResource.visible_to",
    "app/models/my_butterflown.rb" => "counts the person's own waiting mentions through Mention.awaiting_answer_from, which reads through visible_to",
    "app/helpers/taking_part_helper.rb" => "builds an unsaved mention on a part already shown, to ask MentionPolicy; reads nothing",
    "app/views/workspaces/memories/mentions/index.html.erb" => "builds an unsaved mention on a part already read through visible_to, to ask MentionPolicy",
    "app/models/memory/tags.rb" => "reads a memory's reflection through MemoryResource.visible_to and its tags through Tagging.visible_to",
    "app/controllers/workspaces/memories/tags_controller.rb" => "reads the memory and its reflection through visible_to, and taggings through Tagging.visible_to",
    "app/models/memory/gallery.rb" => "reads photos through MemoryResource.visible_to and their memories through browse_for",
    "app/controllers/workspaces/galleries_controller.rb" => "pages the memories Memory::Gallery found for the viewer",
    "app/models/memory/timeline.rb" => "reads every memory from one visible_to relation, for its years, its order and its page",
    "app/controllers/workspaces/timelines_controller.rb" => "pages the memories Memory::Timeline found for the viewer",
    "app/models/memory/search.rb" => "reads memories through visible_to and their parts through MemoryResource.visible_to",
    "app/controllers/workspaces/moderation/photos_controller.rb" => "serves a photo only to an admin whose queue shows a flag or request about it; moderation reads through the item",
    "app/views/workspaces/moderation/_subject.html.erb" => "shows what a flag or request is about to the admins its policy lets review it; moderation reads through the item",
    "app/models/tag.rb" => "lists a community's words on memories read through visible_to, through Tagging.visible_to",
    "app/models/exit_page.rb" => "the exit page, the other door: a former member's own memories and parts through on_exit_page_of",
    "app/views/exits/show.html.erb" => "lists the exit page's memories and the person's own parts, read through on_exit_page_of",
    "app/views/exits/downloads/show.html.erb" => "the exit page's memories and own parts as a file, read through on_exit_page_of",
    "app/helpers/exits_helper.rb" => "names the exit page's memories and reflections, already read through on_exit_page_of",
    "app/models/concerns/writes_rich_text_files.rb" => "writes a record's own rich text and takes up its files; never shows",
    "app/models/stored_file.rb" => "declares the stored file attachable to rich text; reads no memory",
    "app/models/stored_file/rehoming.rb" => "moves older files onto the writing that holds them; never shows",
    "app/jobs/stored_file/rehome_job.rb" => "points one text at its moved files; never shows"
  }

  # Constants under Memory that read nothing themselves, or only through visible_to. Reviewed; add with a reason.
  named_inside = {
    Composing: "the rules of the author's form; its constants read nothing",
    Credit: "a name for a person; reads one membership",
    Feed: "builds feed cards from memories already read through visible_to",
    Moment: "when a memory happened, from its text; reads nothing",
    Reading: "reads one memory's resources, comments, mentions and tags through visible_to",
    Reflecting: "the writer's own parts on a memory already read through visible_to; ReflectionPolicy guards it",
    Linking: "its constants set how far a chain is read and how many choices the picker offers",
    Search: "reads memories through visible_to and their parts through MemoryResource.visible_to"
  }

  # Narrower: only these methods of a file, each reviewed with a reason. A class or module statement that
  # only opens a namespace is never a read.
  allowed_methods = {
    "app/helpers/tags_helper.rb" => {
      tags_frame_id: "asks whether a tag's target is the memory already shown, to name its frame; reads nothing",
      tag_target_heading: "asks whether a tag's target is the memory already shown, to name it; reads nothing",
      tag_target_name: "asks whether a tag's target is the memory already shown, to name it in a sentence; reads nothing"
    },
    "app/helpers/memories_helper.rb" => {
      picked_people_errors: "reads the errors on the people the author named, on their own form"
    },
    "app/controllers/health_controller.rb" => {
      unreadable_photo_originals: "counts photo originals by their key's fingerprint, once, for /up; never reads one"
    },
    "lib/deploy_check.rb" => {
      initialize: "defaults to counting photo originals by their key's fingerprint; never reads one"
    },
    "app/models/memory_resource/photo/original.rb" => {
      unreadable_count: "counts originals by their key's fingerprint, for deploy:check; never shows one"
    },
    "app/controllers/memory_photos/originals_controller.rb" => {
      show: "finds only the signed-in contributor's own photo, to give them its original; never anyone else's"
    },
    "app/controllers/workspaces/memory_resources/keepings_controller.rb" => {
      create: "rescues the keeping rule's refusal by name; reads nothing",
      visibility: "names the audiences a kept memory may have; reads nothing"
    },
    "app/controllers/workspaces/memories_controller.rb" => {
      resource_params: "filters the author's own form parameters, keeping body for captions; reads nothing"
    },
    "app/controllers/workspaces/memories/reflections_controller.rb" => {
      resource_params: "filters the writer's own form parameters, keeping body for captions; reads nothing"
    },
    "app/models/memory/reading.rb" => {
      links_the_author_may_remove: "only the memory's own author's link ids, to take off; the memories show through visible_to"
    },
    "app/models/memory_resource/keeping.rb" => {
      photo_parts: "names the writer's own photos, to use again, on an original they can no longer see; never shows it",
      held_by_moderation?: "asks whether moderation hid the author's own words on the original; never shows them",
      follow_the_original: "links the kept memory to its original; each end still shows only through visible_to"
    }
  }

  ruby_of = lambda do |file, source|
    file.end_with?(".erb") ? ActionView::Template::Handlers::ERB::Erubi.new(source).src : source
  end

  # A mention is gated when it is the receiver of a reader, or sits anywhere inside policy_scope(...).
  offenders = lambda do |sources|
    sources.flat_map do |file, source|
      next [] if allowed.key?(file)

      found = []
      visit = lambda do |node, ancestors|
        mention =
          case node
          when Prism::ConstantReadNode then constants.include?(node.name)
          when Prism::SymbolNode then calls.include?(node.unescaped.to_sym)
          when Prism::CallNode
            calls.include?(node.name) || (node.name == :resources && node.receiver&.slice&.match?(/memor/i)) ||
              node.name == :rich_text_words
          end
        if mention
          parent = ancestors.last
          gated = (parent.is_a?(Prism::CallNode) && readers.include?(parent.name) && parent.receiver.equal?(node)) ||
            ancestors.any? { |a| a.is_a?(Prism::CallNode) && a.name == :policy_scope && a.receiver.nil? } ||
            ((parent.is_a?(Prism::ClassNode) || parent.is_a?(Prism::ModuleNode)) && parent.constant_path.equal?(node)) ||
            (parent.is_a?(Prism::ConstantPathNode) && parent.parent.equal?(node) && node.name == :Memory &&
              named_inside.key?(parent.name)) ||
            ancestors.any? { |a| a.is_a?(Prism::DefNode) && allowed_methods.fetch(file, {}).key?(a.name) }
          found << "#{file}:#{node.location.start_line}" unless gated
        end
        node.compact_child_nodes.each { |child| visit.call(child, ancestors + [ node ]) }
      end
      visit.call(Prism.parse(ruby_of.call(file, source)).value, [])
      found
    end
  end

  watched_sources = lambda do
    Dir[Rails.root.join("{app,lib}/**/*.{rb,erb}")].sort.to_h { |file| [ file.delete_prefix("#{Rails.root}/"), File.read(file) ] }
  end

  it "finds no read of memories that skips visible_to" do
    found = offenders.call(watched_sources.call)

    expect(found).to be_empty,
      "These lines read memories without Memory.visible_to or policy_scope:\n  #{found.join("\n  ")}\n" \
      "Read through `@workspace.memories.visible_to(Current.user)` or `policy_scope(...)`, or add the file " \
      "to `allowed` here with a reason."
  end

  it "catches every read it is written against, including ones dressed up to look gated" do
    planted = [
      "Memory.find(params[:id])",
      "Memory.unscoped.find(id) # visible_to",
      "Memory.find(1); label = \"visible_to\"",
      "@workspace.memories.visible_to(user).or(@workspace.memories)",
      "Workspace.includes(:memories)",
      "Workspace.joins(:memories)",
      "memories.count",
      "workspace.method(:memories).call",
      "model = Memory",
      "MemoryResource.where(memory_id: ids)",
      "MemoryAccess.where(user: user)",
      "memory.accesses.pluck(:user_id)",
      "Mention.where(mentioned_user: user)",
      "resource.mentions.pending",
      "memory.resources.each { |resource| resource }",
      "@memory.resources.first",
      "workspace.memories.first.resources",
      "Memory::Visibility",
      "Memory::LeftBehind.purge",
      "memory.own_parts.first",
      "memory.own_resources.where(kind: 'photo')",
      "MemoryLink.where(upstream_id: id)",
      "ActionText::RichText.where(record_type: 'MemoryResource')",
      "ActionText::EncryptedRichText.find(id).body",
      "part.rich_text_words.body"
    ]
    files = planted.each_with_index.to_h { |line, i| [ "app/models/x#{i}.rb", "#{line}\n" ] }
    files["app/views/x/index.html.erb"] = "<% @workspace.memories.each do |memory| %><% end %>\n"

    caught = offenders.call(files).map { |offender| offender.split(":").first }.uniq

    expect(caught).to match_array(files.keys)
  end

  it "allows a file's listed method, and only that method" do
    file = allowed_methods.keys.first
    method = allowed_methods.fetch(file).keys.first
    source = <<~RUBY
      class MemoryResource < ApplicationRecord
        def #{method} = memory.resources.where(kind: "photo")
        def elsewhere = memory.resources.first
      end
    RUBY

    expect(offenders.call(file => source)).to eq([ "#{file}:3" ])
  end

  # Defined in the source, as an instance or class method, by its exact name: `?` and `!` included.
  defines = ->(source, method) { source.match?(/def (self\.)?#{Regexp.escape(method.to_s)}(?![\w?!])/) }

  it "keeps every allowed method in its file" do
    missing = allowed_methods.flat_map do |file, methods|
      methods.keys.reject { |method| defines.call(Rails.root.join(file).read, method) }.map { |method| "#{file}##{method}" }
    end

    expect(missing).to be_empty
  end

  it "finds an allowed method by its exact name, whether an instance or a class method" do
    expect(defines.call("def self.unreadable_originals\n", :unreadable_originals)).to be(true)
    expect(defines.call("def held_by_moderation? = true\n", :held_by_moderation?)).to be(true)
    expect(defines.call("def held_by_moderation = true\n", :held_by_moderation?)).to be(false)
    expect(defines.call("def held_by_moderation_x? = true\n", :held_by_moderation?)).to be(false)
    expect(defines.call("def photo_parts_old\n", :photo_parts)).to be(false)
    expect(defines.call("def photo_parts!\n", :photo_parts)).to be(false)
  end

  it "lets the sanctioned reads through" do
    sanctioned = {
      "app/controllers/x_controller.rb" => <<~RUBY,
        @memories = @workspace.memories.visible_to(Current.user)
        @memory = policy_scope(@workspace.memories).find(params[:id])
        Memory.visible_to(user).exists?(id)
        Mention.visible_to(user).where(mentioned_user: user)
        Memory.on_exit_page_of(user).exists?(id)
        MemoryResource.visible_to(user).exists?(id)
        memory.resources.visible_to(user)
        MemoryResource.reflections_for(user).where(memory_id: ids)
        Memory::Feed.new(page, viewer: user)
        Memory::Credit.of(person, community: community)
        @project.resources.kept.positioned
        @workspace.memories
          .visible_to(Current.user)
      RUBY
      "app/views/x/index.html.erb" => "<% @workspace.memories.visible_to(Current.user).each do |memory| %><% end %>\n"
    }

    expect(offenders.call(sanctioned)).to be_empty
  end

  it "names only constants that exist under Memory" do
    expect(named_inside.keys.reject { |name| Memory.const_defined?(name, false) }).to be_empty
  end

  it "lists only files that exist" do
    expect(allowed.keys.reject { |file| Rails.root.join(file).exist? }).to be_empty
  end
end
