require "rails_helper"

RSpec.describe StoredFile::SvgDrawing do
  def svg(inner = "", attributes: 'width="40" height="20"')
    %(<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" #{attributes}>#{inner}</svg>)
  end

  def plain_svg
    svg(%(<title>A blue square</title><desc>On a white page</desc><rect width="40" height="20" fill="blue"/>))
  end

  def drawn(source, **options) = described_class.draw(StringIO.new(source), **options)

  def refused_reason(source, **options)
    drawn(source, **options)
  rescue StoredFile::Cleaning::Refused => refusal
    refusal.reason
  end

  def refusal_of(source, **options)
    drawn(source, **options)
    nil
  rescue StoredFile::Cleaning::Refused => refusal
    refusal
  end

  def turbulent_svg
    turbulence = %(<feTurbulence baseFrequency="0.9" numOctaves="20"/>) * 10
    svg(%(<filter id="f">#{turbulence}</filter><rect width="4096" height="4096" filter="url(#f)"/>), attributes: %(width="4096" height="4096"))
  end

  def pixels_of(cleaned) = Vips::Image.new_from_buffer(cleaned.bytes, "")

  # Its own child by pid: other specs in a worker leave children (exiftool, qpdf) of their own.
  def spawned_pids
    pids = []
    allow(Open3).to receive(:spawn).and_wrap_original { |original, *arguments| original.call(*arguments).tap { pids << it } }
    pids
  end

  def wait_until_spawned(pids) = Timeout.timeout(5) { sleep 0.05 until pids.any? }

  describe ".draw" do
    it "draws a plain SVG to a PNG of its declared size" do
      cleaned = drawn(plain_svg)

      expect(cleaned).to have_attributes(content_type: "image/png", extension: "png", width: 40, height: 20)
      expect(pixels_of(cleaned).getpoint(5, 5)).to eq([ 0.0, 0.0, 255.0, 255.0 ])
    end

    it "fits a large drawing within the longest side" do
      longest_side = StoredFiles.config.image.longest_side
      cleaned = drawn(svg(attributes: %(width="#{longest_side * 2}" height="#{longest_side / 2}")))

      expect([ cleaned.width, cleaned.height ]).to eq([ longest_side, longest_side / 4 ])
    end

    it "keeps no text chunk in the PNG it draws" do
      cleaned = drawn(plain_svg)

      expect(StoredFile::Cleaning.metadata_free?(cleaned.bytes, "image/png")).to be true
    end

    it "keeps this process's SVG loader blocked while a drawing runs" do
      pids = spawned_pids
      drawing = Thread.new { refused_reason(turbulent_svg, deadline: 2) }
      wait_until_spawned(pids)

      expect { Vips::Image.new_from_buffer(plain_svg, "") }.to raise_error(Vips::Error)
    ensure
      drawing&.join
    end

    it "draws an svg root that names no namespace" do
      expect(drawn(%(<svg width="40" height="20"><rect width="40" height="20"/></svg>)).width).to eq(40)
    end

    it "draws the five entities XML itself defines" do
      cleaned = drawn(svg(%(<title>Salt &amp; pepper &lt;&gt; &quot;&apos;</title>)))

      expect(cleaned.width).to eq(40)
    end
  end

  describe "refusing what is not a plain SVG" do
    it "refuses a root that is not svg" do
      expect(refused_reason(%(<html xmlns="http://www.w3.org/1999/xhtml"><body/></html>))).to eq(:not_allowed)
    end

    it "refuses an SVG element that is not the root" do
      expect(refused_reason(%(<g xmlns="http://www.w3.org/2000/svg"><svg/></g>))).to eq(:not_allowed)
    end

    it "refuses an svg root outside the SVG namespace" do
      expect(refused_reason(%(<svg xmlns="http://www.w3.org/1999/xhtml" width="40" height="20"/>))).to eq(:not_allowed)
    end

    it "refuses a document that is not XML" do
      expect(refused_reason("not an image")).to eq(:not_allowed)
    end

    it "refuses a DOCTYPE" do
      source = %(<!DOCTYPE svg PUBLIC "-//W3C//DTD SVG 1.1//EN" "http://www.w3.org/Graphics/SVG/1.1/DTD/svg11.dtd">#{plain_svg})

      expect(refused_reason(source)).to eq(:not_allowed)
    end

    it "refuses an entity declared in a DOCTYPE" do
      source = %(<!DOCTYPE svg [<!ENTITY word "boom">]>#{svg('<title>&word;</title>')})

      expect(refused_reason(source)).to eq(:not_allowed)
    end

    it "refuses an attribute whose prefix names no namespace" do
      source = %(<svg xmlns="http://www.w3.org/2000/svg" width="40" height="20"><image xlink:href="https://example.com/a.png"/></svg>)

      expect(refused_reason(source)).to eq(:not_allowed)
    end

    it "refuses an entity XML does not define" do
      expect(refused_reason(svg("<title>&word;</title>"))).to eq(:not_allowed)
    end

    it "refuses a processing instruction" do
      expect(refused_reason(%(<?xml-stylesheet type="text/css" href="style.css"?>#{plain_svg}))).to eq(:not_allowed)
    end

    it "refuses SVGZ" do
      expect(refused_reason(ActiveSupport::Gzip.compress(plain_svg))).to eq(:not_allowed)
    end

    it "refuses a drawing libvips cannot draw" do
      expect(refused_reason(svg(attributes: 'width="0" height="0"'))).to eq(:not_cleaned)
    end
  end

  describe "refusing what is too large to draw" do
    def padded_to(bytesize)
      source = plain_svg
      source.sub("</svg>", "<!--#{'x' * (bytesize - source.bytesize - 7)}--></svg>")
    end

    def with_elements(count) = svg("<g/>" * (count - 1))

    it "draws an SVG of exactly the size limit" do
      expect(drawn(padded_to(StoredFiles.config.svg[:size])).width).to eq(40)
    end

    it "refuses an SVG over the size limit" do
      expect(refused_reason(padded_to(StoredFiles.config.svg[:size] + 1))).to eq(:too_large)
    end

    it "draws an SVG of exactly the element cap" do
      expect(drawn(with_elements(described_class::ELEMENT_CAP)).width).to eq(40)
    end

    it "refuses an SVG over the element cap" do
      expect(refused_reason(with_elements(described_class::ELEMENT_CAP + 1))).to eq(:too_large)
    end

    it "draws a declared size of exactly the pixel cap" do
      side = Math.sqrt(StoredFiles.config.image.pixels).to_i

      expect(drawn(svg(attributes: %(width="#{side}" height="#{side}"))).width).to eq(StoredFiles.config.image.longest_side)
    end

    it "refuses a declared size over the pixel cap" do
      side = Math.sqrt(StoredFiles.config.image.pixels).to_i

      expect(refused_reason(svg(attributes: %(width="#{side + 1}" height="#{side}")))).to eq(:too_many_pixels)
    end

    {
      "size" => -> { padded_to(StoredFiles.config.svg[:size] + 1) },
      "element" => -> { with_elements(described_class::ELEMENT_CAP + 1) },
      "filter primitive" => -> { with_filter_primitives(described_class::FILTER_PRIMITIVE_CAP + 1) },
      "pixel" => -> { svg(attributes: %(width="#{Math.sqrt(StoredFiles.config.image.pixels).to_i + 1}" height="#{Math.sqrt(StoredFiles.config.image.pixels).to_i}")) }
    }.each do |cap, source|
      it "does not flag a refusal for the #{cap} cap as a deadline" do
        expect(refusal_of(instance_exec(&source)).deadline?).to be false
      end
    end

    def with_filter_primitives(count)
      svg(%(<filter id="f">#{%(<feOffset dx="1"/>) * count}</filter><rect width="40" height="20" filter="url(#f)"/>))
    end

    it "draws exactly the filter primitive cap" do
      expect(drawn(with_filter_primitives(described_class::FILTER_PRIMITIVE_CAP)).width).to eq(40)
    end

    it "refuses more filter primitives than the cap" do
      expect(refused_reason(with_filter_primitives(described_class::FILTER_PRIMITIVE_CAP + 1))).to eq(:too_large)
    end
  end

  describe "a drawing that runs past its deadline" do
    def seconds_to_refuse(source, deadline)
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      [ refused_reason(source, deadline:), Process.clock_gettime(Process::CLOCK_MONOTONIC) - started ]
    end

    def many_rects_svg
      rects = %(<rect width="4096" height="4096" opacity=".5"/>) * (described_class::ELEMENT_CAP - 2)
      svg(rects, attributes: %(width="4096" height="4096"))
    end

    it "refuses turbulence that would draw for minutes, soon after the deadline" do
      reason, seconds = seconds_to_refuse(turbulent_svg, 1)

      expect(reason).to eq(:too_large)
      expect(seconds).to be < 4
    end

    it "refuses thousands of full-canvas shapes soon after the deadline" do
      reason, seconds = seconds_to_refuse(many_rects_svg, 1)

      expect(reason).to eq(:too_large)
      expect(seconds).to be < 4
    end

    it "is flagged as a deadline refusal" do
      expect(refusal_of(turbulent_svg, deadline: 1).deadline?).to be true
    end

    it "leaves no drawing process behind, running or unreaped" do
      pids = spawned_pids

      refused_reason(turbulent_svg, deadline: 1)

      expect { Process.wait(pids.sole, Process::WNOHANG) }.to raise_error(Errno::ECHILD)
    end

    it "kills the drawing process when the waiting thread is killed first, as at shutdown" do
      pids = spawned_pids
      drawing = Thread.new { refused_reason(turbulent_svg, deadline: 60) }
      wait_until_spawned(pids)

      drawing.kill.join(5)

      expect { Process.wait(pids.sole, Process::WNOHANG) }.to raise_error(Errno::ECHILD)
    end

    it "writes nothing to stderr when it stops a drawing at the deadline" do
      expect { refused_reason(turbulent_svg, deadline: 1) }.not_to output.to_stderr_from_any_process
    end

    it "has the drawing process end itself at the deadline, as it must when no parent is left to kill it" do
      command = [ RbConfig.ruby, described_class::RASTERIZER.to_s, StoredFiles.config.image.pixels.to_s, "4096", "1" ]
      status = Open3.popen2(*command, pgroup: true) do |stdin, stdout, waiter|
        stdin.write(turbulent_svg)
        stdin.close
        waiter.join(5) || Process.kill("KILL", -waiter.pid)
        stdout.read
        waiter.value
      end

      expect([ status.exited?, status.success? ]).to eq([ true, false ])
    end

    it "gives the drawing process a clock of its own, so it ends even when nothing kills it" do
      pids = spawned_pids
      allow(Process).to receive(:kill)
      drawing = Thread.new { refused_reason(turbulent_svg, deadline: 1) }

      outcome = drawing.join(6)&.value

      expect([ outcome, pids.map { Process.wait(it, Process::WNOHANG) rescue :reaped } ]).to eq([ :too_large, [ :reaped ] ])
    ensure
      pids&.each { system("kill", "-9", it.to_s) } unless outcome
    end

    it "writes nothing to stderr when the waiting thread is killed first" do
      pids = spawned_pids
      drawing = Thread.new { refused_reason(turbulent_svg, deadline: 60) }
      wait_until_spawned(pids)

      expect { drawing.kill.join(5) }.not_to output.to_stderr_from_any_process
    end
  end

  describe "trusting only a whole PNG from the drawing process" do
    def png_chunk(type, data = "".b) = [ data.bytesize ].pack("N") + type.b + data + [ Zlib.crc32(type + data) ].pack("N")

    def genuine_png = Vips::Image.black(4, 4).write_to_buffer(".png", strip: true)

    def png_with_sides(width, height)
      genuine_png.sub(/IHDR.{13}.{4}/mn) { |chunk| png_chunk("IHDR", [ width, height ].pack("NN") + chunk.byteslice(12, 5))[4..] }
    end

    def drawing_or_refusal_for_output(bytes)
      Dir.mktmpdir do |directory|
        File.binwrite(File.join(directory, "output.png"), bytes)
        File.write(File.join(directory, "child.rb"), %($stdout.binmode.write(File.binread(#{File.join(directory, 'output.png').dump}))\n))
        stub_const("StoredFile::SvgDrawing::RASTERIZER", Pathname(File.join(directory, "child.rb")))
        refused_reason(plain_svg)
      end
    end

    it "keeps a whole PNG" do
      expect(drawing_or_refusal_for_output(genuine_png)).to have_attributes(width: 4, height: 4)
    end

    it "refuses bytes after IEND" do
      expect(drawing_or_refusal_for_output(genuine_png + "<p>after</p>")).to eq(:not_cleaned)
    end

    it "refuses an XMP chunk after IEND, even when another IEND ends the file" do
      expect(drawing_or_refusal_for_output(genuine_png + png_chunk("iTXt", "XML:com.adobe.xmp\0\0\0\0\0<x/>".b) + png_chunk("IEND"))).to eq(:not_cleaned)
    end

    it "refuses a header wider than the longest side" do
      expect(drawing_or_refusal_for_output(png_with_sides(StoredFiles.config.image.longest_side + 1, 4))).to eq(:not_cleaned)
    end

    it "keeps a header exactly the longest side" do
      expect(drawing_or_refusal_for_output(png_with_sides(StoredFiles.config.image.longest_side, 4))).to have_attributes(width: StoredFiles.config.image.longest_side)
    end
  end

  describe ".suggested_alt" do
    def suggested(source) = described_class.suggested_alt(StringIO.new(source))

    it "joins the title and the description" do
      expect(suggested(plain_svg)).to eq("A blue square — On a white page")
    end

    it "suggests the title alone" do
      expect(suggested(svg("<title>A blue square</title>"))).to eq("A blue square")
    end

    it "suggests the description alone" do
      expect(suggested(svg("<desc>On a white page</desc>"))).to eq("On a white page")
    end

    it "squashes the whitespace" do
      expect(suggested(svg("<title>\n  A   blue\tsquare  </title><desc>  </desc>"))).to eq("A blue square")
    end

    it "reads only the drawing's own title, not a part's" do
      expect(suggested(svg("<g><title>A part</title></g>"))).to be_nil
    end

    it "suggests nothing when there is neither" do
      expect(suggested(svg)).to be_nil
    end

    it "refuses what drawing refuses" do
      expect { suggested(%(<!DOCTYPE svg>#{plain_svg})) }.to raise_error(StoredFile::Cleaning::Refused)
    end
  end

  describe "never fetching" do
    # A real listener, not WebMock: librsvg's own requests never pass through Ruby.
    def connections_while_drawing
      server = TCPServer.new("127.0.0.1", 0)
      outcome = refused_reason(yield("http://127.0.0.1:#{server.addr[1]}"))
      [ outcome, server.accept_nonblock(exception: false) == :wait_readable ? 0 : 1 ]
    ensure
      server&.close
    end

    def red_png_in(directory)
      path = File.join(directory, "red.png")
      Vips::Image.black(8, 8).new_from_image([ 255, 0, 0 ]).copy(interpretation: :srgb).write_to_file(path)
      path
    end

    it "refuses a remote image href without requesting it" do
      outcome, connections = connections_while_drawing { |host| svg(%(<image href="#{host}/red.png" width="40" height="20"/>)) }

      expect([ outcome, connections ]).to eq([ :not_allowed, 0 ])
    end

    it "refuses a remote xlink:href on a use without requesting it" do
      outcome, connections = connections_while_drawing { |host| svg(%(<use xlink:href="#{host}/shapes.svg#square"/>)) }

      expect([ outcome, connections ]).to eq([ :not_allowed, 0 ])
    end

    it "refuses a remote CSS url without requesting it" do
      outcome, connections = connections_while_drawing { |host| svg(%(<rect width="40" height="20" style="fill: URL( '#{host}/paint.svg#p' )"/>)) }

      expect([ outcome, connections ]).to eq([ :not_allowed, 0 ])
    end

    it "refuses a stylesheet import without requesting it" do
      outcome, connections = connections_while_drawing { |host| svg(%(<style>@import "#{host}/style.css";</style>)) }

      expect([ outcome, connections ]).to eq([ :not_allowed, 0 ])
    end

    it "refuses an escaped CSS url" do
      expect(refused_reason(svg(%(<style>rect { fill: u\\72l(http://127.0.0.1/p.svg#p) }</style>)))).to eq(:not_allowed)
    end

    it "refuses a local file href" do
      Dir.mktmpdir do |directory|
        expect(refused_reason(svg(%(<image href="file://#{red_png_in(directory)}" width="40" height="20"/>)))).to eq(:not_allowed)
      end
    end

    it "never reads a local file into the drawing, even past the checks" do
      Dir.mktmpdir do |directory|
        source = svg(%(<image href="file://#{red_png_in(directory)}" width="40" height="20"/><image href="red.png" width="40" height="20"/>))
        arguments = [ described_class::RASTERIZER.to_s, StoredFiles.config.image.pixels.to_s, "4096", "10" ]
        png, status = Open3.capture2(RbConfig.ruby, *arguments, stdin_data: source, binmode: true, chdir: directory)

        expect([ status.success?, Vips::Image.new_from_buffer(png, "").extract_band(0).max ]).to eq([ true, 0.0 ])
      end
    end

    it "refuses a relative href" do
      expect(refused_reason(svg(%(<image href="red.png" width="40" height="20"/>)))).to eq(:not_allowed)
    end

    it "refuses a data URL href" do
      expect(refused_reason(svg(%(<image href="data:image/png;base64,iVBORw0KGgo=" width="40" height="20"/>)))).to eq(:not_allowed)
    end

    it "draws references within the document" do
      source = svg(%(<defs><linearGradient id="g"><stop offset="0" stop-color="blue"/></linearGradient><rect id="r" width="40" height="20"/></defs>) +
        %(<use href="#r" fill="url(#g)"/><use xlink:href="#r" style="fill: url('#g')"/>))

      expect(pixels_of(drawn(source)).getpoint(5, 5)).to eq([ 0.0, 0.0, 255.0, 255.0 ])
    end
  end
end
