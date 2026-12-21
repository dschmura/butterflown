require "rails_helper"

RSpec.describe "OmniAuth strategies" do
  def configured_strategies
    builder = Rails.application.middleware.find { |middleware| middleware.klass == OmniAuth::Builder }
    strategy = OmniAuth::Builder.new(->(_env) { [ 200, {}, [] ] }, &builder.block).to_app
    strategies = {}
    while strategy.is_a?(OmniAuth::Strategy)
      strategies[strategy.options.name.to_sym] = strategy
      strategy = strategy.app
    end
    strategies
  end

  it "requests the scope each OAuth provider's verified_email signal depends on" do
    strategies = configured_strategies

    missing = Rails.application.config.x.oauth_providers.filter_map do |key, entry|
      required = entry[:verified_email_scope]
      granted = strategies.fetch(key).options.scope.to_s.split(/[\s,]+/)
      "#{key} (needs #{required.inspect}, has #{granted.inspect})" unless required.present? && granted.include?(required)
    end

    expect(missing).to be_empty,
      "OAuth providers whose verified_email signal lacks its scope: #{missing.join('; ')}"
  end
end
