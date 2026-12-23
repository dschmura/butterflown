require "rails_helper"
require "prism"

# A hand-written check-and-message pair gets copied into new specs beside the helper (#1354).
RSpec.describe "Code smell: AAA assertions go through expect_aaa_in_both_themes" do
  def both_themes_calls(source)
    nodes = [ Prism.parse(source).value ]
    lines = []
    while (node = nodes.shift)
      lines << node.location.start_line if node.is_a?(Prism::CallNode) &&
        %i[axe_clean_in_both_themes? axe_violations_in_both_themes].include?(node.name)
      nodes.concat(node.compact_child_nodes)
    end
    lines.sort
  end

  # path => exact count, so a rename or a new use in an exempt file fails too.
  def reviewed_calls
    {
      # Reads the violations list itself, to prove a planted violation is detected.
      "spec/system/axe_teardown_audit_spec.rb" => 4
    }
  end

  def calls_by_file
    Dir[Rails.root.join("spec/**/*.rb")].sort.to_h do |path|
      [ path.delete_prefix("#{Rails.root}/"), both_themes_calls(File.read(path)) ]
    end.except("spec/support/axe_accessibility.rb").reject { |_path, lines| lines.empty? }
  end

  it "has no spec calling the underlying both-themes pair" do
    offenders = calls_by_file.except(*reviewed_calls.keys)

    expect(offenders).to be_empty,
      "Write `expect_aaa_in_both_themes` (it takes the axe options, include: and exclude:):\n  " \
      "#{offenders.flat_map { |path, lines| lines.map { |line| "#{path}:#{line}" } }.join("\n  ")}"
  end

  it "holds each reviewed file to its exact count" do
    expect(calls_by_file.slice(*reviewed_calls.keys).transform_values(&:size)).to eq(reviewed_calls)
  end

  it "catches each spelling of the old form (positive control)" do
    planted = [
      "expect(axe_clean_in_both_themes?).to be(true), axe_violations_in_both_themes.join",
      "expect(axe_clean_in_both_themes?(axe_options)).to be(true),\n  \"AAA violations: \#{axe_violations_in_both_themes(axe_options).join}\"",
      "expect(axe_clean_in_both_themes?(include: scope)).to(\n  be(true),\n  axe_violations_in_both_themes(include: scope).join\n)",
      "expect(axe_clean_in_both_themes?(exclude: [])).to eq(true)",
      "expect(axe_clean_in_both_themes?).to be_truthy",
      "clean = axe_clean_in_both_themes?\nexpect(clean).to be(true)",
      "expect(axe_violations_in_both_themes).to be_empty",
      "violations = axe_violations_in_both_themes\nexpect(violations).to be_empty"
    ]

    expect(planted.reject { |source| both_themes_calls(source).any? }).to eq([])
  end

  it "passes the helper and a comment that names the pair" do
    source = "# axe_clean_in_both_themes? toggles themes\nexpect_aaa_in_both_themes(include: scope)\n"

    expect(both_themes_calls(source)).to eq([])
  end
end
