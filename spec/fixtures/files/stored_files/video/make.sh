#!/bin/sh
# Writes the video fixtures, with planted metadata, into the directory given (default: beside this script).
# Test patterns, sine tones, made-up tags and a position at sea. Needs ffmpeg (with libx264, libx265 and libvpx), exiftool and perl.
set -eu
cd "${1:-$(dirname "$0")}"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
quiet="-v error -y"
x264="-c:v libx264 -preset ultrafast -pix_fmt yuv420p"
place="+12.3456-045.6789/"

# A phone clip: 96x64 stored, displayed rotated a quarter turn, with a position, a make, a model and its software.
ffmpeg $quiet -f lavfi -i "testsrc2=s=96x64:r=15:d=2" -f lavfi -i "sine=frequency=440:duration=2:sample_rate=22050" $x264 -c:a aac -b:a 32k "$work/upright.mov"
ffmpeg $quiet -display_rotation 90 -i "$work/upright.mov" -c copy -metadata location="$place" -metadata make=Planted_make -metadata model=Planted_model \
  -metadata title=Planted_title -metadata comment=Planted_comment phone.mov
exiftool -q -overwrite_original "-Keys:GPSCoordinates=12.3456, -45.6789" -Keys:Make=Planted_make -Keys:Model=Planted_model -Keys:Software=Planted_software phone.mov

# Half a second of 4K at 120 frames a second.
ffmpeg $quiet -f lavfi -i "color=c=gray:s=3840x2160:r=120:d=0.5" -f lavfi -i "sine=duration=0.5" $x264 -c:a aac -b:a 16k uhd.mp4

# Ten-bit video tagged HDR (bt2020 primaries, PQ transfer), with no audio.
ffmpeg $quiet -f lavfi -i "testsrc2=s=64x36:r=10:d=1" -vf "setparams=color_primaries=bt2020:color_trc=smpte2084:colorspace=bt2020nc" \
  -c:v libx264 -preset ultrafast -pix_fmt yuv420p10le hdr.mp4

# HDR10 as phones and cameras write it: 10-bit HEVC with mastering-display and content-light-level metadata.
ffmpeg $quiet -f lavfi -i "testsrc2=s=64x36:r=10:d=1" -vf "setparams=color_primaries=bt2020:color_trc=smpte2084:colorspace=bt2020nc" \
  -c:v libx265 -preset ultrafast -pix_fmt yuv420p10le -tag:v hvc1 \
  -x265-params "log-level=error:hdr10=1:repeat-headers=1:master-display=G(13250,34500)B(7500,3000)R(34000,16000)WP(15635,16450)L(10000000,1):max-cll=1000,400" hdr10.mp4

# An SDR clip whose HEVC still carries HDR10's mastering-display and light-level description.
ffmpeg $quiet -f lavfi -i "testsrc2=s=64x36:r=10:d=1" -c:v libx265 -preset ultrafast -pix_fmt yuv420p10le -tag:v hvc1 \
  -x265-params "log-level=error:repeat-headers=1:master-display=G(13250,34500)B(7500,3000)R(34000,16000)WP(15635,16450)L(10000000,1):max-cll=1000,400" mastered.mp4

# Two seconds at about 30 frames a second, at uneven times in milliseconds: the MP4 claims 240 a second and averages
# under 30; the WebM, without its default frame duration, claims 48 and names no average.
uneven="testsrc2=s=64x36:r=30:d=2,settb=1/1000,setpts='(N/30+mod(N*N,7)*0.004)/TB'"
ffmpeg $quiet -f lavfi -i "$uneven" -fps_mode vfr -enc_time_base 1:1000 $x264 -video_track_timescale 1000 vfr.mp4
ffmpeg $quiet -f lavfi -i "testsrc2=s=64x36:r=30:d=2,settb=1/1000,setpts='(N/30+mod(N*7,5)*0.003)/TB'" -fps_mode vfr -enc_time_base 1:1000 \
  -c:v libvpx -b:v 100k vfr.webm
perl -0777 -pi -e 's/\x23\xE3\x83([\x81-\x88])((??{".{" . (ord($1) - 0x80) . "}"}))/"\xEC" . chr(ord($1) + 2) . ("\0" x (ord($1) - 0x7E))/se' vfr.webm

# Two frames of a portrait picture far taller than 1080p.
ffmpeg $quiet -f lavfi -i "color=c=gray:s=1080x4096:r=2:d=1" $x264 tall.mp4

# A subtitle stream and a timecode data track beside the video, and no audio. GoPro's GPMD cannot be written by ffmpeg.
printf '1\n00:00:00,000 --> 00:00:01,000\nPlanted subtitle\n' > "$work/words.srt"
ffmpeg $quiet -f lavfi -i "testsrc2=s=64x36:r=10:d=1" -i "$work/words.srt" -map 0 -map 1 $x264 -c:s mov_text -timecode 01:00:00:00 tracks.mov

# Two audio streams: the first two seconds long, the second one second.
ffmpeg $quiet -f lavfi -i "testsrc2=s=64x36:r=10:d=2" -f lavfi -i "sine=frequency=440:duration=2" -f lavfi -i "sine=frequency=880:duration=1" \
  -map 0 -map 1 -map 2 $x264 -c:a aac -b:a 32k two_audio.mp4

# Six seconds whose timestamps are divided by 4, so the file claims a second and a half.
ffmpeg $quiet -f lavfi -i "testsrc2=s=64x36:r=10:d=6" -f lavfi -i "sine=frequency=500:duration=6:sample_rate=16000" $x264 -c:a aac -b:a 16k \
  -bsf:v "setts=ts=TS/4" -bsf:a "setts=ts=TS/4" squeezed.mp4

# Six honest seconds in a Matroska file whose header is rewritten to claim one second (1000 ms).
ffmpeg $quiet -f lavfi -i "testsrc2=s=64x36:r=10:d=6" -f lavfi -i "sine=frequency=500:duration=6" $x264 -c:a libopus -b:a 16k long_header_short.mkv
perl -0777 -pi -e 's/\x44\x89\x88.{8}/"\x44\x89\x88" . pack("d>", 1000)/se' long_header_short.mkv

# Three seconds of picture alone whose timestamps are stretched a hundredfold, in a header rewritten to claim one second.
ffmpeg $quiet -f lavfi -i "testsrc2=s=64x36:r=10:d=3" $x264 -bsf:v "setts=ts=TS*100" stretched.mkv
perl -0777 -pi -e 's/\x44\x89\x88.{8}/"\x44\x89\x88" . pack("d>", 1000)/se' stretched.mkv

# One plain clip in each remaining container, and a Matroska file holding only sound.
ffmpeg $quiet -f lavfi -i "testsrc2=s=64x36:r=10:d=1" -f lavfi -i "sine=duration=1" -c:v libvpx -b:v 100k -c:a libopus -b:a 16k plain.webm
ffmpeg $quiet -f lavfi -i "testsrc2=s=64x36:r=10:d=1" -f lavfi -i "sine=duration=1" $x264 -c:a aac -b:a 16k plain.mkv
ffmpeg $quiet -f lavfi -i "testsrc2=s=64x36:r=10:d=1" -f lavfi -i "sine=duration=1" $x264 -c:a aac -b:a 16k -f mp4 -brand M4V plain.m4v
ffmpeg $quiet -f lavfi -i "sine=duration=1" -c:a libopus -b:a 16k sound_only.mkv

# Sound alone in an M4A, and sound with only a cover picture in an MP4 (the cover is a video stream flagged attached_pic).
ffmpeg $quiet -f lavfi -i "sine=duration=1" -c:a aac -b:a 16k sound.m4a
ffmpeg $quiet -f lavfi -i "color=c=gray:s=64x64:d=1" -frames:v 1 "$work/cover.png"
ffmpeg $quiet -f lavfi -i "sine=duration=1" -i "$work/cover.png" -map 0 -map 1 -c:a aac -b:a 16k -c:v png -disposition:v attached_pic -f mp4 cover_only.mp4
ls -l *.mov *.mp4 *.mkv *.webm *.m4v *.m4a
