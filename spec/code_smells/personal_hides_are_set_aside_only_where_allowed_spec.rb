require "rails_helper"

# `counting_hidden_for_me: true` sets a person's "hide for me" aside. Anywhere else it would show them what they
# hid, or tell someone else that they hid it; parsed, so a comment can't pass it. See /docs/developer/moderation.
RSpec.describe "Code smell: personal hides are set aside only where allowed" do
  # Reviewed; add with a reason.
  allowed = {
    "app/models/memory/visibility.rb" => "defines visible_to, and hidden_for lists what they hid for them to take off",
    "app/models/memory_resource/visibility.rb" => "passes the setting through, and keeps a hidden memory's resources counted for it",
    "app/models/comment.rb" => "passes the setting through to the memory and resource reads",
    "app/models/personal_hide.rb" => "hiding something counts what they already hid, to hide one resource of a hidden memory",
    "app/models/removal_request.rb" => "a personal hide never costs the requester the right to ask",
    "app/models/flag.rb" => "a personal hide never costs the flagger the right to flag",
    "app/models/mention.rb" => "a mention of them on a memory they hid still waits for their answer",
    "app/policies/flag_policy.rb" => "a personal hide never costs a member or admin the right to flag or hide directly",
    "app/policies/removal_request_policy.rb" => "a personal hide never costs the requester the right to ask",
    "app/policies/personal_hide_policy.rb" => "hiding counts what they already hid, as the model's own check does",
    "app/controllers/workspaces/memories/hides_controller.rb" => "hides or brings back a memory they hid; never shows it",
    "app/controllers/workspaces/memory_resources/hides_controller.rb" => "hides or brings back a part they hid; never shows it",
    "app/controllers/concerns/flaggable_finding.rb" => "a personal hide never costs a member the right to flag, or an admin to hide directly",
    "app/controllers/workspaces/removal_requests_controller.rb" => "a personal hide never costs the requester the right to ask",
    "app/models/memory_resource/keeping.rb" => "a hide of their own never counts as the original going out of sight",
    "app/models/my_butterflown.rb" => "lists what they hid for themselves, for them to bring back",
    "app/policies/mention_policy.rb" => "asks about someone else's sight, which must not tell that they hid it",
    "app/models/photo/uses.rb" => "a hide of their own never leaves their photo's older words standing in a memory",
    "app/models/memory/people.rb" => "asks whom a viewer may mention, about someone else's sight, which must not tell that they hid it"
  }

  # A keyword argument counting_hidden_for_me: with anything but a literal false.
  setting_aside = lambda do |source|
    found = []
    visit = lambda do |node|
      if node.is_a?(Prism::AssocNode) && node.key.is_a?(Prism::SymbolNode) && node.key.unescaped == "counting_hidden_for_me" &&
          !node.value.is_a?(Prism::FalseNode)
        found << node.location.start_line
      end
      node.compact_child_nodes.each { |child| visit.call(child) }
    end
    visit.call(Prism.parse(source).value)
    found
  end

  it "finds counting_hidden_for_me only in the files allowed to set hides aside" do
    found = Dir[Rails.root.join("{app,lib}/**/*.rb")].sort.flat_map do |file|
      relative = file.delete_prefix("#{Rails.root}/")
      next [] if allowed.key?(relative)

      setting_aside.call(File.read(file)).map { |line| "#{relative}:#{line}" }
    end

    expect(found).to be_empty,
      "These lines set personal hides aside outside the allow-list:\n  #{found.join("\n  ")}\n" \
      "Read with the hides applied, or add the file to the allow-list with a reason."
  end

  it "catches a read that sets hides aside, and ignores a comment or an explicit false" do
    expect(setting_aside.call("Memory.visible_to(user, counting_hidden_for_me: true)")).to eq([ 1 ])
    expect(setting_aside.call("x = 1\nMemory.visible_to(user, counting_hidden_for_me: flag)")).to eq([ 2 ])
    expect(setting_aside.call("# Memory.visible_to(user, counting_hidden_for_me: true)\nMemory.visible_to(user, counting_hidden_for_me: false)")).to eq([])
  end

  it "keeps every allowed file in use, so the list doesn't outlive what it allowed" do
    unused = allowed.keys.reject { |file| setting_aside.call(Rails.root.join(file).read).any? }

    expect(unused).to be_empty
  end
end
