# frozen_string_literal: true

require "rails_helper"

RSpec.describe "provider tokens" do
  it "have no column on authentications" do
    %i[oauth_token oauth_refresh_token oauth_expires_at].each do |column|
      expect(ActiveRecord::Base.connection.column_exists?(:authentications, column)).to be(false), "authentications.#{column} still exists"
    end
  end
end
