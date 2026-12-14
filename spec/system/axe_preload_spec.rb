require "rails_helper"

RSpec.describe "Axe preload", type: :system do
  it "is on every page a system example loads, before any audit injects it" do
    visit new_session_path
    on_first_page = page.evaluate_script("typeof window.axe")
    visit new_session_path

    expect(on_first_page).to eq("object")
    expect(page.evaluate_script("typeof window.axe")).to eq("object")
  end

  it "stays out of frames, so what an audit covers is unchanged" do
    visit new_session_path
    page.execute_script(<<~JS)
      const frame = document.createElement("iframe");
      frame.id = "preload-probe-frame";
      frame.title = "Preload probe";
      frame.srcdoc = "<p>framed</p>";
      document.body.appendChild(frame);
    JS

    expect(page).to have_css("#preload-probe-frame")
    expect(page.evaluate_async_script(<<~JS)).to eq("undefined")
      const done = arguments[arguments.length - 1];
      const frame = document.getElementById("preload-probe-frame");
      const read = () => done(typeof frame.contentWindow.axe);
      frame.contentDocument.readyState === "complete" ? read() : frame.addEventListener("load", read);
    JS
  end
end
