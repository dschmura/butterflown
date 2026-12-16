require "rails_helper"
require "rake"

RSpec.describe "stored_files rake tasks" do
  before(:all) { RakeTasks.load_once }

  def sealed_file(**attributes) = create(:stored_file, **attributes).seal_upload!(StringIO.new("bytes"))

  def with_lost_key(stored_file) = stored_file.tap { it.update!(original_key_fingerprint: "0123456789abcdef") }

  def refused_then_found(stored_file)
    held = stored_file.original_key_fingerprint
    with_lost_key(stored_file).fail_stuck!(stored_file.revision)
    stored_file.tap { it.update!(original_key_fingerprint: held) }
  end

  describe "stored_files:check_keys" do
    it "stops with the refusal, naming the files, while a stored file's key is missing" do
      sealed_file
      lost = with_lost_key(sealed_file)

      expect { RakeTasks.invoke("stored_files:check_keys") }
        .to raise_error(SystemExit).and output(/in the test database .* no longer has: 1\..*^Their ids: #{lost.id} \(waiting\)$/m).to_stderr
    end

    it "names the files whose key is back while another's is still missing" do
      back = refused_then_found(sealed_file(state: "processing"))
      with_lost_key(sealed_file)

      expect { RakeTasks.invoke("stored_files:check_keys") }.to raise_error(SystemExit).and output(/reprocess!.*: #{back.id}$/).to_stdout
    end

    it "says every key is held when none is missing" do
      sealed_file

      expect { RakeTasks.invoke("stored_files:check_keys") }.to output("Every stored file's key is still held.\n").to_stdout
    end

    it "names the files refused while their key was missing, once it is back" do
      back = refused_then_found(sealed_file(state: "processing"))

      expect { RakeTasks.invoke("stored_files:check_keys") }.to output(/reprocess!.*: #{back.id}\nEvery stored file's key is still held\.$/).to_stdout
    end
  end
end
