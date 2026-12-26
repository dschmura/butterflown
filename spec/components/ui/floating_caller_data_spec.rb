require "rails_helper"

RSpec.describe "A controller and an action given to a popover, tooltip or hover card", type: :component do
  def build(component, **data)
    case component
    when "popover"
      render_inline(UI::PopoverComponent.new(label: "Account", **data)) { |popover| popover.with_trigger { "Open" } }
    when "tooltip"
      render_inline(UI::TooltipComponent.new(text: "Two people can edit", **data)) { "Shared" }
    when "hover_card"
      render_inline(UI::HoverCardComponent.new(**data)) { |card| card.with_trigger { "Kim" } }
    end
  end

  def wiring
    wrapper = page.find("[data-controller]", visible: :all)
    [ wrapper["data-controller"].split, wrapper["data-action"].split ]
  end

  %w[popover tooltip hover_card].each do |component|
    {
      "data: { }" => { data: { controller: "visits", action: "click->visits#count" } },
      "data- names" => { "data-controller": "visits", "data-action": "click->visits#count" }
    }.each do |spelling, data|
      it "run after the #{component}'s own when given as #{spelling}" do
        build(component)
        _, own_actions = wiring

        build(component, **data)

        expect(wiring).to eq([ %w[floating visits], [ *own_actions, "click->visits#count" ] ])
        expect(rendered_content.scan("data-controller=").size).to eq(1)
      end
    end
  end
end
