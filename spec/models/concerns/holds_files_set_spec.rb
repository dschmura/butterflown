require "rails_helper"

# Proven on TestHolder (spec/support/test_holders.rb): photos, three at most and labelled front or back, and papers with neither rule.
RSpec.describe HoldsFiles do
  include StoredFileFixtures

  def hold_in_set(holder, slot: :photos, fixture: "gps.jpg", **options)
    holder.public_send(:"add_to_#{slot}!", upload: StringIO.new(fixture_bytes(fixture)), uploader: create(:user), **options)
  end

  describe ".holds_files" do
    it "names the kinds a set takes" do
      expect(TestHolder.papers_kinds).to eq(%i[image pdf])
    end

    it "refuses a slot already declared, as a set or for one file" do
      holder_class = Class.new(ApplicationRecord) do
        self.table_name = "test_holders"
        include HoldsFiles
        holds_file :cover, kinds: %i[image]
        holds_files :photos, kinds: %i[image]
      end

      expect { holder_class.holds_files(:cover, kinds: %i[image]) }.to raise_error(ArgumentError)
      expect { holder_class.holds_file(:photos, kinds: %i[image]) }.to raise_error(ArgumentError)
    end

    it "keeps one model's sets from another's" do
      expect(create(:document).holds_set_in?(:photos)).to be(false)
      expect(TestHolder.new.holds_set_in?(:photos)).to be(true)
    end
  end

  describe "#add_to_<slot>!" do
    it "holds each file last, processing, with its label" do
      holder = TestHolder.create!(workspace: create(:workspace))

      first = hold_in_set(holder, label: "front")
      second = hold_in_set(holder)

      expect(holder.photos_files).to eq([ first, second ])
      expect(first.reload).to have_attributes(holder:, slot: "photos", state: "processing", label: "front", workspace: holder.workspace)
      expect(first).to be_upload_sealed
      expect(StoredFile::ProcessJob).to have_been_enqueued.with(first, first.revision)
    end

    it "keeps the earlier files once a later one is ready" do
      holder = TestHolder.create!
      first = hold_in_set(holder)
      second = hold_in_set(holder)

      [ first, second ].each { it.process(it.revision) }

      expect(holder.photos_files.map(&:state)).to eq(%w[ready ready])
    end

    it "refuses bytes of a kind the set does not take, storing nothing" do
      holder = TestHolder.create!

      expect { hold_in_set(holder, fixture: "sample.pdf") }.to raise_error(HoldsFiles::WrongKind)
      expect(holder.stored_files).to be_empty
    end

    it "counts neither another set's files nor another holder's" do
      holder = TestHolder.create!
      3.times { hold_in_set(TestHolder.create!) }
      3.times { hold_in_set(holder, slot: :papers) }

      photo = hold_in_set(holder)

      expect(photo.reload.position).to eq(0)
    end
  end

  describe "#move_to!" do
    it "puts a file in a place and moves the others along" do
      holder = TestHolder.create!
      first, second, third = Array.new(3) { hold_in_set(holder) }

      third.move_to!(0)

      expect(holder.photos_files).to eq([ third, first, second ])
      expect(third.position).to eq(0)
    end

    it "stops at either end" do
      holder = TestHolder.create!
      first, second, third = Array.new(3) { hold_in_set(holder) }

      first.move_to!(99)
      third.move_to!(-5)

      expect(holder.photos_files).to eq([ third, second, first ])
    end

    it "leaves the holder's other files where they are" do
      holder = TestHolder.create!
      papers = Array.new(2) { hold_in_set(holder, slot: :papers) }
      _first, second = Array.new(2) { hold_in_set(holder) }

      second.move_to!(0)

      expect(holder.papers_files).to eq(papers)
    end

    it "refuses a file in no set" do
      stored_file = create(:stored_file, holder: TestHolder.create!, slot: "picture")

      expect { stored_file.move_to!(0) }.to raise_error(StoredFile::InSet::NotInSet)
    end
  end
end
