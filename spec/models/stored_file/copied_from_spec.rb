require "rails_helper"

RSpec.describe StoredFile do
  describe "#copied_from" do
    it "names the file it was copied from" do
      source = create(:stored_file)
      copy = create(:stored_file, copied_from: source)

      expect(copy.reload.copied_from).to eq(source)
    end

    it "keeps the copy when its source is destroyed, naming nothing" do
      source = create(:stored_file)
      copy = create(:stored_file, copied_from: source)

      source.release!

      expect(copy.reload.copied_from_id).to be_nil
    end
  end
end
