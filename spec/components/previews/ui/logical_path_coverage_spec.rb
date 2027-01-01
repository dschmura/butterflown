# frozen_string_literal: true

require "rails_helper"

# Vendored previews match the gem's taxonomy map; your own need only some unquoted
# @logical_path.
RSpec.describe "Lookbook preview logical_path coverage" do
  preview_root = Rails.root.join("spec/components/previews/ui")

  sections = [
    "Forms & Inputs", "Actions", "Overlays", "Navigation",
    "Feedback & Status", "Data Display", "Media", "Layout"
  ]

  expected = {
    "input" => "Forms & Inputs", "textarea" => "Forms & Inputs", "select" => "Forms & Inputs",
    "checkbox" => "Forms & Inputs", "radio_group" => "Forms & Inputs", "switch" => "Forms & Inputs",
    "toggle" => "Forms & Inputs", "toggle_group" => "Forms & Inputs", "range" => "Forms & Inputs",
    "number_input" => "Forms & Inputs", "search_input" => "Forms & Inputs",
    "file_input" => "Forms & Inputs", "input_otp" => "Forms & Inputs", "combobox" => "Forms & Inputs",
    "date_picker" => "Forms & Inputs", "timepicker" => "Forms & Inputs", "calendar" => "Forms & Inputs",
    "rating_input" => "Forms & Inputs", "floating_label" => "Forms & Inputs", "label" => "Forms & Inputs",
    "autocomplete" => "Forms & Inputs", "wysiwyg" => "Forms & Inputs",
    "quote" => "Forms & Inputs",
    "form_field" => "Forms & Inputs", "form_draft" => "Forms & Inputs",
    "fieldset" => "Forms & Inputs",
    "sensitive_input" => "Forms & Inputs",
    "form_builder" => "Forms & Inputs", "error_summary" => "Forms & Inputs", "copy" => "Forms & Inputs",
    "field_group" => "Forms & Inputs",
    "chip_group" => "Forms & Inputs",
    "tag_group" => "Forms & Inputs",
    "input_group" => "Forms & Inputs",
    "button" => "Actions", "button_group" => "Actions", "speed_dial" => "Actions", "command" => "Actions",
    "toolbar" => "Actions",
    "dialog" => "Overlays", "drawer" => "Overlays", "sheet" => "Overlays",
    "popover" => "Overlays", "tooltip" => "Overlays", "hover_card" => "Overlays",
    "dropdown_menu" => "Overlays", "context_menu" => "Overlays", "menubar" => "Overlays",
    "navbar" => "Navigation", "sidebar" => "Navigation", "breadcrumb" => "Navigation",
    "tabs" => "Navigation", "bottom_nav" => "Navigation", "mega_menu" => "Navigation",
    "navigation_menu" => "Navigation", "footer" => "Navigation",
    "link" => "Navigation",
    "alert" => "Feedback & Status", "banner" => "Feedback & Status", "badge" => "Feedback & Status",
    "progress" => "Feedback & Status", "spinner" => "Feedback & Status", "skeleton" => "Feedback & Status",
    "indicator" => "Feedback & Status", "stepper" => "Feedback & Status",
    "toast_trigger" => "Feedback & Status",
    "toaster" => "Feedback & Status",
    "empty_state" => "Feedback & Status",
    "meter" => "Feedback & Status",
    "deferred" => "Feedback & Status",
    "card" => "Data Display", "list_group" => "Data Display", "data_table" => "Data Display",
    "metadata_list" => "Data Display", "table" => "Data Display",
    "tree" => "Data Display",
    "timeline" => "Data Display", "accordion" => "Data Display", "collapsible" => "Data Display",
    "stat" => "Data Display",
    "chat_bubble" => "Data Display", "avatar" => "Data Display", "kbd" => "Data Display",
    "rating" => "Data Display", "chart" => "Data Display",
    "sparkline" => "Data Display",
    "code_block" => "Data Display",
    "markdown" => "Data Display",
    "image" => "Media", "picture" => "Media", "figure" => "Media", "gallery" => "Media",
    "audio" => "Media", "video" => "Media", "embed" => "Media", "iframe" => "Media",
    "carousel" => "Media", "qr_code" => "Media", "device_mockup" => "Media",
    "map_area" => "Media", "aspect_ratio" => "Media",
    "separator" => "Layout", "scroll_area" => "Layout", "resizable" => "Layout"
  }

  components = Dir.glob(preview_root.join("*_component_preview.rb"))
    .map { |p| File.basename(p, "_component_preview.rb") }
  vendored = components.reject { |name| VendoredComponents.own?(name) }

  it "covers every vendored preview in the expected taxonomy map" do
    expect(vendored).to include("kbd", "form_draft")
    expect(vendored - expected.keys).to be_empty
    expect(expected.keys - vendored).to be_empty
  end

  components.each do |component|
    it "#{component} declares its @logical_path" do
      src = File.read(preview_root.join("#{component}_component_preview.rb"))
      actual = src[/^\s*#\s*@logical_path\s+(.+?)\s*$/, 1]
      expect(actual).not_to be_nil, "#{component}: missing @logical_path tag"
      next unless vendored.include?(component)

      expect(sections).to include(actual)
      expect(actual).to eq(expected[component])
    end
  end
end
