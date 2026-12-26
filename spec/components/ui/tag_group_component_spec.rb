# frozen_string_literal: true

require "rails_helper"

RSpec.describe UI::TagGroupComponent, type: :component do
  def render_reviewers(people = { "Ada" => 1, "Grace" => 2 }, empty: nil, **options)
    render_inline(described_class.new(label: "Reviewers", name: "article[reviewer_ids]", **options)) do |group|
      people.each { |label, value| group.with_item(label: label, value: value) }
      group.with_empty { empty } if empty
    end
  end

  it "is a named group holding a real list of tags" do
    render_reviewers

    expect(page).to have_css("[role='group'][aria-labelledby='article_reviewer_ids-label']")
    expect(page).to have_css("#article_reviewer_ids-label", exact_text: "Reviewers")
    expect(page.all("ul[role='list'] > li").map { |tag| tag.text.strip }).to eq(%w[Ada Grace])
  end

  it "sends each tag's value, after a blank one so that removing them all is saved" do
    render_reviewers

    sent = page.all("input[type='hidden']", visible: :all)
    expect(sent.map { |input| [ input[:name], input.value ] })
      .to eq([ "", "1", "2" ].map { |value| [ "article[reviewer_ids][]", value ] })
  end

  it "leaves the blank value out when asked" do
    render_reviewers(include_hidden: false)

    expect(page).to have_css("input[type='hidden']", visible: :all, count: 2)
    expect(page).to have_no_css("input[value='']", visible: :all)
  end

  it "names each remove button after its tag, and hides it until it works" do
    render_reviewers

    name = I18n.t!("modelrails_ui.tag_group.remove", label: "Ada")
    expect(page).to have_css("li button[hidden][aria-label='#{name}']", visible: :all)
  end

  it "says when there are no tags, in your words if you give any" do
    render_reviewers({})
    expect(page).to have_text(I18n.t!("modelrails_ui.tag_group.empty"))

    render_reviewers({}, empty: "Nobody yet")
    expect(page).to have_text("Nobody yet")
  end

  # A page refresh matches tags by id, so the id can't follow the tag's place in the list.
  it "keeps a tag's id when another tag goes" do
    render_reviewers
    before = page.find("li", text: "Grace")[:id]

    render_reviewers({ "Grace" => 2 })

    expect(page.find("li")[:id]).to eq(before)
  end

  it "runs a controller of yours beside its own" do
    render_reviewers(data: { controller: "auto-submit" })

    expect(page).to have_css("[role='group'][data-controller='tag-group auto-submit']")
  end

  it "refuses a group without a name, a blank tag and the same value twice" do
    expect { render_reviewers(label: " ") }.to raise_error(ArgumentError, /label: can't be blank/)
    expect { render_reviewers(name: nil) }.to raise_error(ArgumentError, /Pass name: or id:/)
    expect { render_reviewers({ "Ada" => nil }) }.to raise_error(ArgumentError, /value: can't be blank/)
    expect { render_reviewers({ "Ada" => 1, "Ada again" => "1" }) }.to raise_error(ArgumentError, /two tags have the value "1"/)
  end
end
