require "rails_helper"

RSpec.describe Operator do
  def configure_contact(value)
    allow(Rails.configuration.x.operator).to receive(:contact).and_return(value)
  end

  describe ".contact" do
    it "is the configured contact, trimmed" do
      configure_contact("  conduct@example.org ")

      expect(described_class.contact).to eq("conduct@example.org")
    end

    [ nil, "", "   " ].each do |value|
      it "is nil when the contact is #{value.inspect}" do
        configure_contact(value)

        expect(described_class.contact).to be_nil
      end
    end
  end

  describe ".contact_href" do
    it "mails an email address" do
      configure_contact("conduct@example.org")

      expect(described_class.contact_href).to eq("mailto:conduct@example.org")
    end

    it "links a web address as it is" do
      configure_contact("https://help.example.org/conduct")

      expect(described_class.contact_href).to eq("https://help.example.org/conduct")
    end

    [ "a?bcc=someone@example.org", "a%0Abcc@example.org", "javascript:alert(1)", "ftp://example.org/x",
      "https://example.org/ x", "Call the front desk" ].each do |value|
      it "links nowhere for #{value.inspect}" do
        configure_contact(value)

        expect(described_class.contact_href).to be_nil
      end
    end

    it "links nowhere when no contact is configured" do
      configure_contact(nil)

      expect(described_class.contact_href).to be_nil
    end
  end

  it "reads OPERATOR_CONTACT, unset by default" do
    expect(Rails.configuration.x.operator.contact).to be_nil
  end
end
