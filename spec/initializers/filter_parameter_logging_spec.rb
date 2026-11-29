require "rails_helper"

# config/initializers/filter_parameter_logging.rb feeds two surfaces at once:
# request-log parameter filtering and ActiveRecord's `filter_attributes`
# (Rails mirrors `config.filter_parameters` into it at boot). `#inspect` is
# the emergent behavior of that mirror, so it is what these examples assert —
# a personal-data attribute that prints in a console or an error report
# prints in the logs too.
RSpec.describe "personal-data parameters are filtered" do
  it "filters a user's name" do
    output = User.new(first_name: "Ada", last_name: "Lovelace").inspect

    expect(output).to include('first_name: [FILTERED]', 'last_name: [FILTERED]')
  end

  it "filters what an author or reporter writes to the admins" do
    expect(RemovalRequest.new(author_note: "My own front door").inspect).to include("author_note: [FILTERED]")
    expect(ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters).filter("note" => "Followed me home"))
      .to eq("note" => "[FILTERED]")
  end
end
