require "rails_helper"

RSpec.describe StoredFile::CaptionCleaning do
  def cleaned(source) = described_class.clean(StringIO.new(source)).bytes

  def vtt(text, timing: "00:01.000 --> 00:02.000") = "WEBVTT\n\n#{timing}\n#{text}\n"

  # The text of the only cue, below its timing line.
  def cue_text(source) = cleaned(source).delete_prefix("WEBVTT\n\n").lines.drop(1).join.chomp

  def refused_reason(source)
    described_class.clean(StringIO.new(source))
    nil
  rescue StoredFile::Cleaning::Refused => refusal
    refusal.reason
  end

  describe "the file it gives back" do
    it "turns an SRT into WebVTT, without its numbers" do
      source = "1\r\n00:00:01,000 --> 00:00:02,500\r\nHello.\r\n\r\n2\r\n01:02:03,004 --> 01:02:04,000\r\nTwo\r\nlines.\r\n"

      result = described_class.clean(StringIO.new(source))

      expect(result).to have_attributes(content_type: "text/vtt", extension: "vtt", width: nil, height: nil)
      expect(result.bytes).to eq("WEBVTT\n\n00:00:01.000 --> 00:00:02.500\nHello.\n\n01:02:03.004 --> 01:02:04.000\nTwo\nlines.\n")
    end

    it "writes a VTT again from its cues, so its header, names, notes, styles and regions are gone" do
      source = <<~VTT
        WEBVTT - Made by Jane on her laptop
        X-TIMESTAMP-MAP=LOCAL:00:00:00.000

        STYLE
        ::cue { background: url(https://example.com/seen) }

        REGION
        id:low

        NOTE Jane says check this

        jane-1
        00:01.000 --> 00:02.000
        Hello.
      VTT

      result = cleaned(source)

      expect(result).to eq("WEBVTT\n\n00:00:01.000 --> 00:00:02.000\nHello.\n")
    end

    it "reads a file that starts with a byte order mark" do
      result = cleaned("﻿#{vtt("Héllo.")}")

      expect(result).to eq("WEBVTT\n\n00:00:01.000 --> 00:00:02.000\nHéllo.\n")
    end

    it "keeps where a cue sits, and drops any other setting" do
      result = cleaned(vtt("Hi", timing: "00:01.000 --> 00:02.000 line:0 position:20%,line-left align:start region:low onload:x"))

      expect(result).to include("00:00:01.000 --> 00:00:02.000 line:0 position:20%,line-left align:start\n")
    end

    it "takes only the cues from a page that holds some" do
      result = cleaned("<html><script>alert(1)</script></html>\n\n00:01.000 --> 00:02.000\nHi\n")

      expect(result).to eq("WEBVTT\n\n00:00:01.000 --> 00:00:02.000\nHi\n")
    end

    it "gives back the same file when it cleans its own output" do
      once = cleaned(vtt("<v Ana & Bo>Fish <b>& chips</b> &lt;3</v>"))

      expect(cleaned(once)).to eq(once)
    end
  end

  describe "a cue's text" do
    it "keeps bold, italic, underline and who is speaking" do
      marked = "<v Ana>One</v> <b>two</b> <i>three</i> <u>four</u>"

      expect(cue_text(vtt(marked))).to eq(marked)
    end

    it "drops every other tag and keeps the words inside" do
      marked = %(<script>a</script><c.loud>b</c><lang en>c</lang><ruby>d<rt>e</rt></ruby><00:01.500>f<font color="red">g</font><img src=x onerror=y>h)

      expect(cue_text(vtt(marked))).to eq("abcdefgh")
    end

    it "drops a tag's class and attributes" do
      expect(cue_text(vtt(%(<b.big onclick="x">Hi</b> <v.loud Ana>there</v>)))).to eq("<b>Hi</b> <v Ana>there</v>")
    end

    it "closes what was left open, ends one speaker where the next begins, and drops a close with no open" do
      expect(cue_text(vtt("<v Ana>Hi\n<v Bo>Yes <b>now</i>"))).to eq("<v Ana>Hi\n</v><v Bo>Yes <b>now</b></v>")
    end

    it "writes a loose angle bracket or ampersand as text" do
      expect(cue_text(vtt("1 < 2 & 3 > 2 &amp; &lt;b&gt; &copy;"))).to eq("1 &lt; 2 &amp; 3 &gt; 2 &amp; &lt;b&gt; &amp;copy;")
    end

    it "drops SRT's drawing codes and control characters" do
      expect(cue_text(vtt("{\\an8}Up\u0000 \u0007top"))).to eq("Up top")
    end
  end

  describe "cues" do
    it "starts a new cue at a timing line with no blank line before it" do
      result = cleaned("1\n00:00:01,000 --> 00:00:02,000\nOne\n00:00:03,000 --> 00:00:04,000\nTwo\n")

      expect(result).to eq("WEBVTT\n\n00:00:01.000 --> 00:00:02.000\nOne\n\n00:00:03.000 --> 00:00:04.000\nTwo\n")
    end

    it "drops a cue that doesn't end after it starts, has no words, or has an impossible time" do
      source = <<~VTT
        WEBVTT

        00:02.000 --> 00:02.000
        Nothing

        00:03.000 --> 00:04.000
        <c></c>

        00:75.000 --> 00:80.000
        Never

        00:05.000 --> 00:06.000
        Kept
      VTT

      expect(cleaned(source)).to eq("WEBVTT\n\n00:00:05.000 --> 00:00:06.000\nKept\n")
    end

    it "ends a cue at a line holding an arrow, so its text never reads as another cue's timing" do
      expect(cleaned(vtt("Hi\nbad --> line\nlost"))).to eq("WEBVTT\n\n00:00:01.000 --> 00:00:02.000\nHi\n")
    end
  end

  describe "a refusal" do
    it "refuses a file with no cue in it" do
      expect([ "WEBVTT\n", "Just some words.\n", "" ].map { refused_reason(it) }).to all(eq(:not_allowed))
    end

    it "refuses a picture, whatever cue follows it" do
      expect(refused_reason(file_fixture("avatar.png").binread + "\n\n00:01.000 --> 00:02.000\nHi\n".b)).to eq(:not_allowed)
    end

    it "refuses text that is not UTF-8" do
      expect(refused_reason(vtt("Héllo").encode("UTF-16"))).to eq(:not_allowed)
      expect(refused_reason(vtt("Héllo").encode("ISO-8859-1"))).to eq(:not_allowed)
    end
  end

  # One worker cleans images and captions in turn, so a hostile file must not hold it. The bound is loose for a busy
  # machine: the slowest took about a second on a Mac.
  it "reads a megabyte of hostile text in seconds" do
    sources = [ "<", "<b>", "</i>", "<b></i>", "&", "{\\", "<v a", " ", "--> ", "00:01.000 -->" ].map { vtt(it * (1.megabyte / it.bytesize)) }
    sources << vtt("x", timing: "00:01.000#{" " * 1.megabyte}")

    seconds = sources.map do |source|
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      refused_reason(source)
      Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
    end

    expect(seconds).to all(be < 15)
  end
end
