require "rails_helper"

RSpec.describe "Where a speed dial's actions are", type: :system do
  def open_at(position)
    visit "/rails/view_components/ui/speed_dial_component/default?position=#{position}"
    find("[data-speed-dial-target=fab]").click
    expect(page).to have_css("[data-speed-dial-target=panel]")
  end

  def edges_of(selector)
    find(selector).evaluate_script("(({ left, right }) => [ left, right ])(this.getBoundingClientRect())")
  end

  %w[bottom_right bottom_left bottom_center].each do |position|
    it "keeps them on a phone's screen at #{position}, a long one included" do
      with_viewport(ResponsiveViewport::PHONE) do
        open_at position
        page.execute_script("document.querySelector('[data-speed-dial-target=panel] a').append(' from a template that somebody in the workspace shared')")

        left, right = edges_of("[data-speed-dial-target=panel]")

        expect(left).to be >= 0
        expect(right).to be <= ResponsiveViewport::PHONE
      end
    end
  end

  it "starts every line of a long label at the same edge, in a link and in a button" do
    with_viewport(ResponsiveViewport::PHONE) do
      open_at "bottom_right"

      lines = page.all("[data-speed-dial-target=panel] > *", count: 3).map do |action|
        action.evaluate_script(<<~JS)
          (() => {
            this.append(" from a template that somebody in the workspace shared")
            const text = document.createRange()
            text.selectNodeContents(this)
            return Array.from(text.getClientRects(), ({ top, left }) => [ Math.round(top), Math.round(left) ])
          })()
        JS
      end

      lines.each do |line|
        starts = line.group_by(&:first).values.map { |pieces| pieces.map(&:last).min }
        expect(starts.size).to be > 1
        expect(starts.uniq.size).to eq(1)
      end
    end
  end

  it "centres them over a button at the bottom centre" do
    open_at "bottom_center"

    centres = %w[fab panel].map { |part| edges_of("[data-speed-dial-target=#{part}]").sum / 2 }

    expect(centres.last).to be_within(1).of(centres.first)
  end

  it "takes Tab from the button into the actions, and not past them" do
    open_at "bottom_right"
    page.execute_script("document.body.insertAdjacentHTML('beforeend', '<button class=btn-primary>Elsewhere</button>')")

    cdp_press("Tab")

    expect(focused_text).to eq("New document")
  end
end
