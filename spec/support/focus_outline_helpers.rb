module FocusOutlineHelpers
  # Whether something the focused element sits in cuts its outline off.
  def outline_is_cut_off?
    cdp_evaluate(<<~JS)
      (() => {
        const focused = document.activeElement
        const { outlineWidth, outlineOffset, outlineStyle } = getComputedStyle(focused)
        if (outlineStyle === "none") throw new Error("no outline on " + focused.outerHTML)
        const reach = parseFloat(outlineWidth) + parseFloat(outlineOffset)
        const box = focused.getBoundingClientRect()
        for (let around = focused.parentElement; around; around = around.parentElement) {
          if (around === document.body || getComputedStyle(around).overflowX === "visible") continue
          const edge = around.getBoundingClientRect()
          if (box.left - reach < edge.left || box.right + reach > edge.right || box.top - reach < edge.top || box.bottom + reach > edge.bottom) return true
        }
        return false
      })()
    JS
  end

  def tab_until_focused(selector)
    reached = 60.times.any? do
      cdp_press("Tab")
      cdp_evaluate("document.activeElement.matches(#{selector.to_json})")
    end
    expect(reached).to be(true), "Tab never reached #{selector}"
  end
end

RSpec.configure do |config|
  config.include FocusOutlineHelpers, type: :system
end
