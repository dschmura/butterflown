# frozen_string_literal: true

require "rails_helper"
require "rubygems/package"

RSpec.describe DatabaseBackup do
  def in_temporary_dir
    Dir.mktmpdir { |path| yield Pathname.new(path) }
  end

  def bucket_in(dir)
    DatabaseBackup::Bucket.new(ActiveStorage::Service::DiskService.new(root: dir.join("bucket").to_s))
  end

  def database_in(dir) = dir.join("production.sqlite3")

  def files_in(dir) = dir.join("files").tap(&:mkpath)

  def backup_in(dir, destination: bucket_in(dir), deployment: "production")
    described_class.new(database: database_in(dir), files: files_in(dir), destination: destination, deployment: deployment)
  end

  def write_rows(path, *names)
    SQLite3::Database.new(path.to_s) do |db|
      db.execute("PRAGMA journal_mode = WAL")
      db.execute("CREATE TABLE IF NOT EXISTS people (name TEXT)")
      names.each { |name| db.execute("INSERT INTO people (name) VALUES (?)", [ name ]) }
    end
  end

  def names_in(path)
    db = SQLite3::Database.new(path.to_s)
    db.execute("SELECT name FROM people ORDER BY name").flatten.tap { db.close }
  end

  def upload_file(dir, key, content)
    files_in(dir).join(key[0..1], key[2..3]).tap(&:mkpath).join(key).write(content)
  end

  def entries_in(dir, key)
    archive = dir.join("archive.tar.gz").tap { |path| path.binwrite(bucket_in(dir).download(key)) }
    Zlib::GzipReader.open(archive) do |gzip|
      Gem::Package::TarReader.new(gzip).to_h { |entry| [ entry.full_name, entry.read ] }
    end
  end

  def upload_archive(dir, key, entries)
    io = StringIO.new
    Zlib::GzipWriter.wrap(io) do |gzip|
      Gem::Package::TarWriter.new(gzip) do |tar|
        entries.each { |name, content| tar.add_file_simple(name, 0o644, content.bytesize) { |file| file.write(content) } }
      end
    end
    bucket_in(dir).upload(key, StringIO.new(io.string))
  end

  def as_it_opens(path)
    allow(File).to receive(:open).and_wrap_original do |original, *args, **options, &block|
      yield if args.first.to_s == path.to_s
      original.call(*args, **options, &block)
    end
  end

  def during_copy_of(path)
    allow(IO).to receive(:copy_stream).and_wrap_original do |original, source, *rest|
      yield if source.respond_to?(:path) && source.path == path.to_s
      original.call(source, *rest)
    end
  end

  def yesterdays_backup_in(dir)
    dir.join("out/backups/production/#{1.day.ago.utc.strftime('%Y-%m-%dT%H%M%SZ')}.tar.gz").tap do |path|
      path.dirname.mkpath
      path.write("yesterday")
    end
  end

  describe "#take!" do
    it "uploads one archive holding a copy of the database that opens with its rows" do
      in_temporary_dir do |dir|
        write_rows(database_in(dir), "ada", "grace")

        key = backup_in(dir).take!

        copy = dir.join("copy.sqlite3").tap { |path| path.binwrite(entries_in(dir, key).fetch("database.sqlite3")) }
        expect(names_in(copy)).to eq(%w[ada grace])
      end
    end

    it "puts the uploaded files in the same archive, and nothing else from the storage folder" do
      in_temporary_dir do |dir|
        write_rows(database_in(dir), "ada")
        upload_file(dir, "abcdefgh", "a photo")
        files_in(dir).join("production_cache.sqlite3").write("not an upload")

        key = backup_in(dir).take!

        entries = entries_in(dir, key)
        expect(entries.keys).to contain_exactly("database.sqlite3", "files/ab/cd/abcdefgh")
        expect(entries["files/ab/cd/abcdefgh"]).to eq("a photo")
      end
    end

    it "files each backup under its deployment, by time, and points latest at it" do
      in_temporary_dir do |dir|
        write_rows(database_in(dir), "ada")
        backup = backup_in(dir)

        key = travel_to(Time.utc(2026, 11, 1, 14, 0, 5)) { backup.take! }

        expect(key).to eq("backups/production/2026-11-01T140005Z.tar.gz")
        expect(backup.latest).to eq("backups/production/2026-11-01T140005Z.tar.gz")
      end
    end

    it "keeps one deployment's latest apart from another's" do
      in_temporary_dir do |dir|
        write_rows(database_in(dir), "ada")
        production = backup_in(dir)
        staging = backup_in(dir, deployment: "staging")

        production_key = production.take!
        staging.take!

        expect(production.latest).to eq(production_key)
      end
    end

    it "leaves out an upload deleted just before it is opened, and says so" do
      in_temporary_dir do |dir|
        write_rows(database_in(dir), "ada")
        upload_file(dir, "abcdefgh", "kept")
        upload_file(dir, "ijklmnop", "purged")
        purged = files_in(dir).join("ij/kl/ijklmnop")
        backup = backup_in(dir)
        allow(Rails.logger).to receive(:warn)
        as_it_opens(purged) { FileUtils.rm_f(purged) }

        key = backup.take!

        expect(entries_in(dir, key)).to include("files/ab/cd/abcdefgh" => "kept")
        expect(entries_in(dir, key).keys).to contain_exactly("database.sqlite3", "files/ab/cd/abcdefgh")
        expect(backup.latest).to eq(key)
        expect(Rails.logger).to have_received(:warn).with(/#{Regexp.escape(key)}.*left out 1 uploaded file deleted while it ran.*\/docs\/developer\/backups/)
      end
    end

    it "keeps an upload that is still arriving as it stood, and says so" do
      in_temporary_dir do |dir|
        write_rows(database_in(dir), "ada")
        upload_file(dir, "abcdefgh", "a photo")
        arriving = files_in(dir).join("ab/cd/abcdefgh")
        allow(Rails.logger).to receive(:warn)
        during_copy_of(arriving) { File.write(arriving, " still arriving", mode: "a") }

        key = backup_in(dir).take!

        expect(entries_in(dir, key).fetch("files/ab/cd/abcdefgh")).to eq("a photo")
        expect(Rails.logger).to have_received(:warn).with(/holds 1 uploaded file that changed while it was copied/)
      end
    end

    it "reports both in one line when one upload goes and another changes" do
      in_temporary_dir do |dir|
        write_rows(database_in(dir), "ada")
        upload_file(dir, "abcdefgh", "a photo")
        upload_file(dir, "ijklmnop", "purged")
        arriving = files_in(dir).join("ab/cd/abcdefgh")
        purged = files_in(dir).join("ij/kl/ijklmnop")
        allow(Rails.logger).to receive(:warn)
        during_copy_of(arriving) { File.write(arriving, " still arriving", mode: "a") }
        as_it_opens(purged) { FileUtils.rm_f(purged) }

        backup_in(dir).take!

        expect(Rails.logger).to have_received(:warn).once.with(/left out 1 uploaded file deleted while it ran; it holds 1 uploaded file that changed/)
      end
    end

    it "reports what it left out even when pruning fails" do
      in_temporary_dir do |dir|
        write_rows(database_in(dir), "ada")
        upload_file(dir, "ijklmnop", "purged")
        purged = files_in(dir).join("ij/kl/ijklmnop")
        destination = bucket_in(dir)
        allow(destination).to receive(:prune).and_raise(Errno::EIO)
        allow(Rails.logger).to receive(:warn)
        as_it_opens(purged) { FileUtils.rm_f(purged) }

        expect { backup_in(dir, destination: destination).take! }.to raise_error(Errno::EIO)

        expect(Rails.logger).to have_received(:warn).with(/left out 1 uploaded file/)
      end
    end

    it "still fails when an upload can't be read for any other reason" do
      in_temporary_dir do |dir|
        write_rows(database_in(dir), "ada")
        upload_file(dir, "abcdefgh", "locked")
        backup = backup_in(dir)
        as_it_opens(files_in(dir).join("ab/cd/abcdefgh")) { raise Errno::EACCES }

        expect { backup.take! }.to raise_error(Errno::EACCES)

        expect(backup.latest).to be_nil
      end
    end

    it "says nothing when every upload held still" do
      in_temporary_dir do |dir|
        write_rows(database_in(dir), "ada")
        upload_file(dir, "abcdefgh", "a photo")
        allow(Rails.logger).to receive(:warn)

        backup_in(dir).take!

        expect(Rails.logger).not_to have_received(:warn)
      end
    end
  end

  describe ".destination" do
    it "is a folder when BACKUP_PATH names one, kept for BACKUP_RETENTION_DAYS" do
      in_temporary_dir do |dir|
        destination = described_class.destination({ "BACKUP_PATH" => dir.to_s, "BACKUP_RETENTION_DAYS" => "7" })

        expect(destination).to be_a(DatabaseBackup::Folder)
        expect(destination.retention).to eq(7.days)
      end
    end

    it "is the object_storage bucket when OBJECT_STORAGE_BUCKET names one" do
      destination = described_class.destination({ "OBJECT_STORAGE_BUCKET" => "app-backups" })

      expect(destination).to be_a(DatabaseBackup::Bucket)
    end

    it "is nothing when neither is set, so backups are off" do
      expect(described_class.destination({})).to be_nil
    end

    [ nil, "", "  " ].each do |blank|
      it "keeps backups 30 days when BACKUP_RETENTION_DAYS is #{blank.inspect}" do
        in_temporary_dir do |dir|
          destination = described_class.destination({ "BACKUP_PATH" => dir.to_s, "BACKUP_RETENTION_DAYS" => blank }.compact)

          expect(destination.retention).to eq(30.days)
          expect(destination.caveat.to_s).not_to include("BACKUP_RETENTION_DAYS")
        end
      end
    end

    it "reads a number with spaces around it" do
      in_temporary_dir do |dir|
        destination = described_class.destination({ "BACKUP_PATH" => dir.to_s, "BACKUP_RETENTION_DAYS" => " 14 " })

        expect(destination.retention).to eq(14.days)
      end
    end

    [ "0", "-7", "7.5", "abc", "30d", "14\n30" ].each do |value|
      it "can't read a retention of #{value.inspect}, and says so instead of guessing" do
        in_temporary_dir do |dir|
          destination = described_class.destination({ "BACKUP_PATH" => dir.to_s, "BACKUP_RETENTION_DAYS" => value })

          expect(destination.retention).to be_nil
          expect(destination.caveat).to include("BACKUP_RETENTION_DAYS is #{value.inspect}")
        end
      end
    end

    it "ignores the retention when a bucket is the destination, which prunes by its own rule" do
      destination = described_class.destination({ "OBJECT_STORAGE_BUCKET" => "app-backups", "BACKUP_RETENTION_DAYS" => "abc" })

      expect(destination).to be_a(DatabaseBackup::Bucket)
      expect(destination.caveat).to be_nil
    end
  end

  describe ".files_root" do
    it "is the folder the Disk service keeps uploads in" do
      in_temporary_dir do |dir|
        files = files_in(dir)
        allow(ActiveStorage::Blob).to receive(:service).and_return(ActiveStorage::Service::DiskService.new(root: files.to_s))

        expect(described_class.files_root).to eq(files)
      end
    end

    it "is nothing when uploads live in a bucket, which keeps its own copies" do
      in_temporary_dir do |dir|
        allow(ActiveStorage::Blob).to receive(:service).and_return(bucket_in(dir))

        expect(described_class.files_root).to be_nil
      end
    end
  end

  describe "pruning" do
    it "asks the destination to prune after each backup, keeping the new one" do
      in_temporary_dir do |dir|
        write_rows(database_in(dir), "ada")
        bucket = bucket_in(dir)
        allow(bucket).to receive(:prune)

        key = backup_in(dir, destination: bucket).take!

        expect(bucket).to have_received(:prune).with("backups/production", keep: key)
      end
    end

    it "keeps yesterday's backup when BACKUP_RETENTION_DAYS is blank" do
      in_temporary_dir do |dir|
        write_rows(database_in(dir), "ada")
        yesterday = yesterdays_backup_in(dir)
        destination = described_class.destination({ "BACKUP_PATH" => dir.join("out").to_s, "BACKUP_RETENTION_DAYS" => "" })

        backup_in(dir, destination: destination).take!

        expect(yesterday).to exist
      end
    end

    it "takes the backup and keeps yesterday's when BACKUP_RETENTION_DAYS can't be read" do
      in_temporary_dir do |dir|
        write_rows(database_in(dir), "ada")
        yesterday = yesterdays_backup_in(dir)
        destination = described_class.destination({ "BACKUP_PATH" => dir.join("out").to_s, "BACKUP_RETENTION_DAYS" => "0" })

        key = backup_in(dir, destination: destination).take!

        expect(dir.join("out", key)).to exist
        expect(yesterday).to exist
      end
    end
  end

  describe "#latest" do
    it "is nil before the first backup" do
      in_temporary_dir do |dir|
        expect(backup_in(dir).latest).to be_nil
      end
    end
  end

  describe "#restore!" do
    it "puts the latest backup in place of the database and keeps the old file beside it" do
      in_temporary_dir do |dir|
        write_rows(database_in(dir), "ada")
        backup = backup_in(dir)
        backup.take!
        write_rows(database_in(dir), "mallory")

        set_aside = backup.restore!

        expect(names_in(database_in(dir))).to eq(%w[ada])
        expect(names_in(set_aside)).to eq(%w[ada mallory])
      end
    end

    it "brings back uploaded files that are missing" do
      in_temporary_dir do |dir|
        write_rows(database_in(dir), "ada")
        upload_file(dir, "abcdefgh", "a photo")
        backup = backup_in(dir)
        backup.take!
        FileUtils.rm_rf(files_in(dir).join("ab"))

        backup.restore!

        expect(files_in(dir).join("ab/cd/abcdefgh").read).to eq("a photo")
      end
    end

    it "writes files only inside the uploads folder, whatever the archive names" do
      in_temporary_dir do |dir|
        write_rows(database_in(dir), "ada")
        upload_archive(dir, "backups/production/crafted.tar.gz",
          "database.sqlite3" => database_in(dir).binread, "files/../../escaped" => "x")

        backup_in(dir).restore!("backups/production/crafted.tar.gz")

        expect(dir.join("escaped")).not_to exist
        expect(dir.parent.join("escaped")).not_to exist
      end
    end

    it "removes the old database's WAL files, which belong to the file set aside" do
      in_temporary_dir do |dir|
        database = database_in(dir)
        write_rows(database, "ada")
        backup = backup_in(dir)
        backup.take!
        FileUtils.touch([ "#{database}-wal", "#{database}-shm" ])

        backup.restore!

        expect(File.exist?("#{database}-wal")).to be(false)
        expect(File.exist?("#{database}-shm")).to be(false)
      end
    end

    it "restores a named backup instead of the latest" do
      in_temporary_dir do |dir|
        write_rows(database_in(dir), "ada")
        backup = backup_in(dir)
        first = backup.take!
        write_rows(database_in(dir), "grace")
        travel 1.day do
          backup.take!
        end

        backup.restore!(first)

        expect(names_in(database_in(dir))).to eq(%w[ada])
      end
    end

    it "refuses a backup whose database isn't sound, and changes nothing" do
      in_temporary_dir do |dir|
        write_rows(database_in(dir), "ada")
        upload_archive(dir, "backups/production/broken.tar.gz",
          "database.sqlite3" => "not a database", "files/ab/cd/abcdefgh" => "a photo")
        backup = backup_in(dir)

        expect { backup.restore!("backups/production/broken.tar.gz") }.to raise_error(DatabaseBackup::Corrupt)

        expect(names_in(database_in(dir))).to eq(%w[ada])
        expect(files_in(dir).join("ab/cd/abcdefgh")).not_to exist
      end
    end

    it "refuses a file that isn't an archive at all" do
      in_temporary_dir do |dir|
        write_rows(database_in(dir), "ada")
        bucket_in(dir).upload("backups/production/garbage.tar.gz", StringIO.new("garbage"))
        backup = backup_in(dir)

        expect { backup.restore!("backups/production/garbage.tar.gz") }.to raise_error(DatabaseBackup::Corrupt)

        expect(names_in(database_in(dir))).to eq(%w[ada])
      end
    end

    it "refuses when there is no backup to restore" do
      in_temporary_dir do |dir|
        write_rows(database_in(dir), "ada")
        backup = backup_in(dir)

        expect { backup.restore! }.to raise_error(DatabaseBackup::Missing, /no backup/i)

        expect(names_in(database_in(dir))).to eq(%w[ada])
      end
    end
  end
end
