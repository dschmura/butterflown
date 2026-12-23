require "rails_helper"

RSpec.describe "expect_aaa_in_both_themes exclude:", type: :system do
  def plant_image_without_alt
    page.execute_script(<<~JS)
      const img = document.createElement("img");
      img.id = "axe-probe";
      img.src = "data:image/gif;base64,R0lGODlhAQABAAAAACw=";
      document.body.appendChild(img);
    JS
  end

  def remove_planted_image
    page.execute_script("document.getElementById('axe-probe').remove()")
  end

  it "keeps the excluded subtree out of both themes' audits, and only that" do
    visit new_session_path
    plant_image_without_alt

    expect { expect_aaa_in_both_themes }
      .to raise_error(RSpec::Expectations::ExpectationNotMetError, /\[LIGHT\].*image-alt.*\[DARK\].*image-alt/m)
    expect_aaa_in_both_themes(exclude: [ "#axe-probe" ])

    remove_planted_image
  end
end
