require "rails_helper"

# A stored file's upload is attached by StoredFile::Sealing alone, so no raw byte is stored. See /docs/developer/stored-files.
RSpec.describe "Code smell: uploads are sealed" do
  sealer = "app/models/stored_file/sealing.rb"
  # Blobs made for something other than a stored file's upload, path and method => why.
  blobs = {
    "app/models/stored_file/processing.rb#made_blobs" => "the cleaned file",
    "app/models/stored_file/processing.rb#sealed_from" => "an original, already sealed",
    "app/controllers/direct_uploads_controller.rb#accepted_upload_json" => "a fork's own direct upload, outside StoredFile; the base allows it no type",
    "app/models/photo.rb#hold!" => "a memory photo's own files, cleaned and sealed already",
    "app/models/memory_resource/owned_photo.rb#hold_the_files_of" => "the same files, held by a memory that uses the photo too"
  }

  names = %w[upload upload_blob upload_attachment]
  literal = ->(node) { node.unescaped if node.is_a?(Prism::SymbolNode) || node.is_a?(Prism::StringNode) }
  arguments = ->(call) { call.arguments&.arguments.to_a }

  # `replace_poster!(upload:)`, `add_to_photos!(upload:)`, or the same through `public_send`: a slot's own method, which seals the bytes it is given.
  seals_its_argument = lambda do |call|
    name = call.name.to_s
    if %w[public_send send].include?(name)
      named = arguments.call(call).first
      name = named.is_a?(Prism::InterpolatedSymbolNode) ? named.parts.map { literal.call(it) || "slot" }.join : literal.call(named).to_s
    end
    name.match?(/\A(replace|add_to)_\w+!\z/)
  end

  attached_to = lambda do |call|
    receiver = call.receiver
    case receiver
    when Prism::LocalVariableReadNode then receiver.name if receiver.name == :upload
    when Prism::CallNode then receiver.name if receiver.arguments.nil?
    end
  end

  constant = ->(node) { node.slice.delete_prefix("::") if node.is_a?(Prism::ConstantReadNode) || node.is_a?(Prism::ConstantPathNode) }

  # These skip the model's validation, so this scan alone refuses them.
  writes_by_name = lambda do |call|
    named = arguments.call(call).map { literal.call(it) }
    named.unshift(call.name.to_s) unless %w[public_send send].include?(call.name.to_s)
    %w[update_attribute update_attribute!].include?(named[0]) && names.include?(named[1])
  end

  smell_of_call = lambda do |call, place, exempt|
    name = call.name.to_s
    if %w[attach attach!].include?(name)
      target = attached_to.call(call)
      next "attaches to upload" if target == :upload
      next "attaches to something this can't name" if target.nil?
    end
    next "assigns upload" if names.any? { name == "#{it}=" }
    next "assigns upload by key" if name == "[]=" && names.include?(literal.call(arguments.call(call).first))
    next "writes upload by name" if writes_by_name.call(call)
    next "makes upload's blob or attachment" if name.match?(/\A(build|create)_upload_(blob|attachment)!?\z/)

    making = name.match?(/\A(create|build|new|insert|upsert)/)
    next "makes an attachment by hand" if making && constant.call(call.receiver)&.end_with?("Attachment") && !exempt.key?(place)
    "makes a blob not listed here" if making && constant.call(call.receiver)&.end_with?("Blob") && !exempt.key?(place)
  end

  # Every site in one file that writes an upload, or that can't be told from one, as "path:line what".
  smells = lambda do |path, source, exempt = blobs|
    parsed = Prism.parse(source)
    raise "#{path} does not parse" unless parsed.success?

    found = []
    walk = lambda do |node, method, argument_of, permitted|
      method = node.name if node.is_a?(Prism::DefNode)
      what = case node
      when Prism::CallNode then smell_of_call.call(node, "#{path}##{method}", exempt)
      when Prism::CallOrWriteNode, Prism::CallAndWriteNode, Prism::CallOperatorWriteNode, Prism::CallTargetNode
        "assigns upload" if names.include?((node.is_a?(Prism::CallTargetNode) ? node.name : node.write_name).to_s.delete_suffix("="))
      when Prism::IndexOrWriteNode, Prism::IndexAndWriteNode, Prism::IndexOperatorWriteNode, Prism::IndexTargetNode
        "assigns upload by key" if names.include?(literal.call(arguments.call(node).first))
      when Prism::AssocNode
        "gives an upload: that nothing is known to seal" if names.include?(literal.call(node.key)) && !(argument_of && seals_its_argument.call(argument_of))
      when Prism::SymbolNode, Prism::StringNode
        if names.any? { node.unescaped == "#{it}=" } then "names upload="
        elsif permitted && names.include?(node.unescaped) then "permits upload"
        end
      end
      found << "#{path}:#{node.location.start_line} #{what}" if what

      node.compact_child_nodes.each do |child|
        passed = case node
        when Prism::CallNode then node
        when Prism::ArgumentsNode, Prism::KeywordHashNode then argument_of
        end
        permitting = node.is_a?(Prism::CallNode) && %i[permit permit! expect expect!].include?(node.name) && child.equal?(node.arguments)
        # A pair's key is already reported with the pair.
        pair_key = node.is_a?(Prism::AssocNode) && child.equal?(node.key)
        walk.call(child, method, passed, (permitted || permitting) && !pair_key)
      end
    end
    walk.call(parsed.value, nil, nil, false)
    found
  end

  sources = lambda do
    Dir.glob([ "app/**/*.rb", "lib/**/*.{rb,rake}" ], base: Rails.root).sort.to_h { |path| [ path, Rails.root.join(path).read ] }
  end

  planted = ->(line) { smells.call("app/models/planted.rb", line).map { it.split(" ", 2).last } }

  it "finds an upload written nowhere but in the sealer" do
    found = sources.call.except(sealer).flat_map { |path, source| smells.call(path, source) }

    expect(found).to eq([]), <<~MESSAGE
      These write a stored file's upload, or can't be told from code that does:
        #{found.join("\n  ")}
      fix: StoredFile.create_sealed!(io, **attributes), or stored_file.seal_upload!(io)
      rule: /docs/developer/stored-files (Sealed originals). A blob that is no upload goes in `blobs` here, with its reason.
    MESSAGE
  end

  it "sees the sealer's own blob and attachment, so an empty scan is not a pass" do
    found = smells.call(sealer, sources.call.fetch(sealer)).map { it.split(" ", 2).last }

    expect(found).to contain_exactly("makes a blob not listed here", "gives an upload: that nothing is known to seal")
  end

  it "reads both trees, so a folder it misses is not a pass" do
    counts = sources.call.keys.map { it.split("/").first }.tally

    expect(counts).to match("app" => be > 300, "lib" => be > 25)
  end

  it "lists only methods that still make a blob" do
    scanned = sources.call

    stale = blobs.keys.select do |place|
      path = place.split("#").first
      smells.call(path, scanned.fetch(path), blobs.except(place)).empty?
    end

    expect(stale).to eq([]), "These no longer make a blob or an attachment, so take them out of `blobs` here: #{stale.join(", ")}"
  end

  [
    "StoredFile.create!(kind: 'image', upload: file)",
    "StoredFile.new(upload: file)",
    "stored_files.build(upload: { io:, filename: 'a.jpg' })",
    "stored_file.update!(upload: file)",
    "stored_file.assign_attributes('upload' => file)",
    "attributes = { upload: file }",
    "holder.replace_everything(upload: file)",
    "holder.add_to(upload: file)",
    "holder.replace_picture!(options: { upload: file })",
    "holder.public_send(:update!, upload: file)"
  ].each do |line|
    it "fails on `#{line}`" do
      expect(planted.call(line)).to eq([ "gives an upload: that nothing is known to seal" ])
    end
  end

  {
    "stored_file.upload = file" => "assigns upload",
    "self.upload ||= file" => "assigns upload",
    "stored_file.upload, other = files" => "assigns upload",
    "stored_file.public_send(:upload=, file)" => "names upload=",
    "stored_file.update_attribute(:upload, file)" => "writes upload by name",
    "stored_file.update_attribute!(:upload, file)" => "writes upload by name",
    "stored_file.public_send(:update_attribute!, :upload, file)" => "writes upload by name",
    "stored_file.upload.attach(file)" => "attaches to upload",
    "stored_file&.upload&.attach(file)" => "attaches to upload",
    "upload.attach(io:, filename: 'a.jpg')" => "attaches to upload",
    "upload.attach!(file)" => "attaches to upload",
    "upload = stored_file.upload; upload.attach(file)" => "attaches to upload",
    "stored_file.public_send(name).attach(file)" => "attaches to something this can't name",
    "attached.then { |slot| slot.attach(file) }" => "attaches to something this can't name",
    "ActiveStorage::Blob.create_and_upload!(io:, filename: 'upload')" => "makes a blob not listed here",
    "ActiveStorage::Blob.create_before_direct_upload!(**declared)" => "makes a blob not listed here",
    "ActiveStorage::Attachment.create!(name:, record:, blob:)" => "makes an attachment by hand",
    "stored_file.upload_blob = blob" => "assigns upload",
    "stored_file.upload_blob ||= blob" => "assigns upload",
    "stored_file.upload_attachment = attachment" => "assigns upload",
    "stored_file.public_send(:upload_blob=, blob)" => "names upload=",
    "stored_file.update_attribute(:upload_blob, blob)" => "writes upload by name",
    "stored_file.update!(upload_blob: blob)" => "gives an upload: that nothing is known to seal",
    "stored_file.build_upload_attachment(blob:)" => "makes upload's blob or attachment",
    "stored_file.create_upload_attachment!(blob:)" => "makes upload's blob or attachment",
    "stored_file.create_upload_blob!(key:)" => "makes upload's blob or attachment",
    "stored_file[:upload] = file" => "assigns upload by key",
    "attributes['upload'] = file" => "assigns upload by key",
    "attributes[:upload] ||= file" => "assigns upload by key",
    "attributes[:upload], other = files" => "assigns upload by key",
    "params.permit(:kind, :upload)" => "permits upload",
    "params.require(:stored_file).permit('upload')" => "permits upload",
    "params.permit(project: [ :name, { stored_files: %i[kind upload] } ])" => "permits upload",
    "params.expect(stored_file: [ :upload ])" => "permits upload",
    "params.expect(stored_files: [ [ :kind, :upload ] ])" => "permits upload"
  }.each do |line, what|
    it "fails on `#{line}`" do
      expect(planted.call(line)).to eq([ what ])
    end
  end

  [
    "video.replace_poster!(upload: params[:file], uploader:)",
    "replace_held_file!(slot, kinds, upload:, uploader:)",
    'holder.public_send(:"replace_#{slot}!", upload: file, uploader:)',
    "album.add_to_photos!(upload: params[:file], uploader:)",
    'holder.public_send(:"add_to_#{slot}!", upload: file, uploader:, label:)',
    "def replace_poster!(upload:, uploader:) = seal(upload)",
    "stored_file.original.attach!(blob)",
    "avatar.upload.attached?",
    "bucket.upload(key, file)",
    "params.expect(:file)",
    "params.permit(:uploader_id, documents: [ :title ])",
    "params[:upload]",
    "stored_file.upload_blob.byte_size"
  ].each do |line|
    it "passes `#{line}`" do
      expect(planted.call(line)).to eq([])
    end
  end
end
