require "rails_helper"

# Self-test for the centralized Stimulus barrier in
# spec/support/stimulus_ready.rb. The gate was an allow-list of two paths
# (#525, #837), so 536 `visit` calls across 164 system spec files got no
# wait at all and raced controller boot on loaded shards. #837 asked for the
# gate to be widened rather than annotated call site by call site; these
# examples pin the three properties that makes safe: it covers ordinary app
# paths, it does not wait on a page that has no controllers to wait for, and
# it still fails loud instead of returning a silent false.
RSpec.describe "Stimulus readiness gate", type: :system do
  it "gates an ordinary app path, not just an allow-list" do
    allow(self).to receive(:wait_for_stimulus_controllers).and_call_original

    visit new_session_path

    expect(self).to have_received(:wait_for_stimulus_controllers).at_least(:once)
  end

  it "leaves every controller on the page connected once visit returns" do
    visit new_session_path

    expect(all_stimulus_controllers_connected?).to be(true)
  end

  # A page with nothing to wait for must not spend the barrier's budget and
  # must not raise, or every controller-less page would time out.
  it "treats a page with no controllers as ready" do
    visit new_session_path
    page.execute_script(
      "document.querySelectorAll('[data-controller]').forEach((e) => e.removeAttribute('data-controller'))"
    )

    expect(all_stimulus_controllers_connected?).to be(true)
    expect { using_wait_time(0.1) { wait_for_stimulus_controllers } }.not_to raise_error
  end

  # The barrier's value is that an exhausted wait is distinguishable from a
  # satisfied one, and that the message names what never connected.
  it "raises and names the identifier when a controller never connects" do
    visit new_session_path
    page.execute_script(<<~JS)
      const el = document.createElement("div");
      el.setAttribute("data-controller", "never-going-to-connect");
      document.body.appendChild(el);
    JS

    expect { using_wait_time(0.2) { wait_for_stimulus_controllers } }
      .to raise_error(/never-going-to-connect/)
  end

  it "waits as long as Capybara waits, not a shorter budget of its own" do
    visit new_session_path
    page.execute_script(<<~JS)
      const el = document.createElement("div");
      el.setAttribute("data-controller", "never-going-to-connect");
      document.body.appendChild(el);
    JS

    expect { using_wait_time(0.3) { wait_for_stimulus_controllers } }
      .to raise_error(/never connected after 0\.3s/)
  end
end
