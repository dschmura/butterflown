#!/bin/sh
# Writes the audio fixtures, with planted metadata, into the directory given (default: beside this script).
# Sine tones and made-up titles. Needs ffmpeg and exiftool.
set -eu
cd "${1:-$(dirname "$0")}"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

ffmpeg -v error -y -f lavfi -i "sine=frequency=440:duration=3:sample_rate=22050" -ac 1 "$work/tone.wav"
ffmpeg -v error -y -f lavfi -i "color=c=gray:s=64x64:d=1" -frames:v 1 "$work/cover.jpg"

cat > "$work/chapters.txt" <<'META'
;FFMETADATA1
[CHAPTER]
TIMEBASE=1/1000
START=0
END=1500
title=Planted chapter one
[CHAPTER]
TIMEBASE=1/1000
START=1500
END=3000
title=Planted chapter two
META

planted="-metadata title=Planted_title -metadata artist=Planted_artist -metadata comment=Planted_comment -metadata location=+42.2808-083.7430/"

ffmpeg -v error -y -i "$work/tone.wav" -i "$work/cover.jpg" -i "$work/chapters.txt" -map 0:a -map 1:v -map_metadata 2 -map_chapters 2 \
  -c:a libmp3lame -b:a 32k -c:v copy -id3v2_version 3 -disposition:v attached_pic $planted tagged.mp3
ffmpeg -v error -y -i "$work/tone.wav" -i "$work/chapters.txt" -map 0:a -map_metadata 1 -map_chapters 1 \
  -c:a aac -b:a 32k $planted tagged.m4a
ffmpeg -v error -y -f lavfi -i "sine=frequency=330:duration=2:sample_rate=16000" -af "pan=5.1|FL=c0|FR=c0|FC=c0|LFE=c0|BL=c0|BR=c0" \
  -c:a flac -compression_level 8 -metadata title=Planted_title surround.flac
ffmpeg -v error -y -i "$work/tone.wav" -c:a pcm_s16le -ar 8000 -metadata title=Planted_title plain.wav
ffmpeg -v error -y -f lavfi -i "sine=frequency=550:duration=20:sample_rate=8000" -ac 1 -c:a aac -b:a 8k long.m4a

# Two audio streams, the second flagged default and only a second long.
ffmpeg -v error -y -i "$work/tone.wav" -ss 2 -i "$work/tone.wav" -map 0:a -map 1:a -c:a aac -b:a 32k \
  -disposition:a:0 0 -disposition:a:1 default two_tracks.m4a

# Two MP3s joined: the second part carries a title, an artist and a cover whose EXIF holds a position.
ffmpeg -v error -y -f lavfi -i "sine=frequency=440:duration=1:sample_rate=22050" -ac 1 -c:a libmp3lame -b:a 32k -write_id3v2 0 -write_xing 0 "$work/first.mp3"
exiftool -q -overwrite_original -GPSLatitude=42.28 -GPSLongitude=-83.74 -GPSLatitudeRef=N -GPSLongitudeRef=W "$work/cover.jpg"
ffmpeg -v error -y -i "$work/first.mp3" -i "$work/cover.jpg" -map 0:a -map 1:v -c:a copy -c:v copy -id3v2_version 3 -disposition:v attached_pic \
  -metadata title=Joined_title -metadata artist=Joined_artist -write_xing 0 "$work/second.mp3"
cat "$work/first.mp3" "$work/second.mp3" > joined.mp3

# A 6 second recording whose timestamps are divided by 4, so its header says 1.5 seconds.
ffmpeg -v error -y -f lavfi -i "sine=frequency=500:duration=6:sample_rate=16000" -c:a aac -b:a 16k -bsf:a "setts=ts=TS/4" fake_length.m4a

exiftool -q -overwrite_original -GPSLatitude=42.28 -GPSLongitude=-83.74 -Artist=Planted_artist tagged.m4a
ls -l *.mp3 *.m4a *.flac *.wav
