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

  it "filters a direct upload's file name" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)

    expect(filter.filter("blob" => { "filename" => "jane-doe-biopsy.jpg", "byte_size" => 12 })).to eq("blob" => { "filename" => "[FILTERED]", "byte_size" => 12 })
  end
end
