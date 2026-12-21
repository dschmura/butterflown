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

  def scope_gaps(registry, granted_scopes)
    registry.filter_map do |key, entry|
      next unless entry[:verified_email]

      required = entry[:verified_email_scope]
      granted = granted_scopes.fetch(key)
      "#{key} (needs #{required.inspect}, has #{granted.inspect})" unless required.present? && granted.include?(required)
    end
  end

  it "requests the scope each OAuth provider's verified_email signal depends on" do
    granted_scopes = configured_strategies.transform_values { |strategy| strategy.options.scope.to_s.split(/[\s,]+/) }

    gaps = scope_gaps(Rails.application.config.x.oauth_providers, granted_scopes)

    expect(gaps).to be_empty, "OAuth providers whose verified_email signal lacks its scope: #{gaps.join('; ')}"
  end

  it "asks no scope of an OAuth provider that opts out of verified_email" do
    registry = { opted_out: { verified_email: nil }, vouching: { verified_email: "flag", verified_email_scope: "email" } }

    gaps = scope_gaps(registry, opted_out: [ "profile" ], vouching: [ "profile" ])

    expect(gaps).to eq([ 'vouching (needs "email", has ["profile"])' ])
  end
end
