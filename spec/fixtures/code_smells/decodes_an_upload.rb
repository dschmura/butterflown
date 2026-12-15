# A decoding site outside StoredFile, which spec/code_smells/uploads_decode_only_in_stored_file_spec.rb must refuse.
Vips::Image.new_from_file(ARGV.first)
system("ffprobe", ARGV.first)
