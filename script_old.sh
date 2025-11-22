#!/bin/bash
set -e

# Check if correct number of arguments provided
if [ $# -ne 3 ]; then
    echo "Usage: $0 <output> <file1> <file2>"
    echo "Example: $0 output.avi BigBuckBunny.avi file2.mp4"
    exit 1
fi

output_file="$1"
file1="$2"
file2="$3"

# Extract file1's extension for output format
file1_extension="${file1##*.}"

# Clean up previous files
rm -f file2_update.*
rm -f file1_update.*
rm -f "$output_file"

echo "Processing: $file1 + $file2 -> $output_file"
echo

# Get video information with keys - ALWAYS use first video stream
video_info=$(ffprobe -v error -select_streams v:0 \
  -show_entries stream=r_frame_rate,width,height,pix_fmt,codec_name \
  -of default=noprint_wrappers=1 "$file1")

echo "Video info:"
echo "$video_info"
echo

# Get audio information with keys - ALWAYS use first audio stream
audio_info=$(ffprobe -v error -select_streams a:0 \
  -show_entries stream=sample_rate,channels,codec_name,bit_rate \
  -of default=noprint_wrappers=1 "$file1")

echo "Audio info:"
echo "$audio_info"
echo

# Parse video info with keys using cut
fps=$(echo "$video_info" | grep "r_frame_rate=" | cut -d'=' -f2)
width=$(echo "$video_info" | grep "width=" | cut -d'=' -f2)
height=$(echo "$video_info" | grep "height=" | cut -d'=' -f2)
pixfmt=$(echo "$video_info" | grep "pix_fmt=" | cut -d'=' -f2)
video_codec=$(echo "$video_info" | grep "codec_name=" | cut -d'=' -f2)

# Parse audio info with keys using cut
ar=$(echo "$audio_info" | grep "sample_rate=" | cut -d'=' -f2)
ac=$(echo "$audio_info" | grep "channels=" | cut -d'=' -f2)
audio_codec=$(echo "$audio_info" | grep "codec_name=" | cut -d'=' -f2)
audio_bitrate=$(echo "$audio_info" | grep "bit_rate=" | cut -d'=' -f2)

# Create resolution string
res="${width}x${height}"

# Display parsed values
echo "Parsed values:"
echo "FPS: $fps"
echo "Width: $width"
echo "Height: $height"
echo "Pixel Format: $pixfmt"
echo "Video Codec: $video_codec"
echo "Sample Rate: $ar"
echo "Audio Channels: $ac"
echo "Audio Codec: $audio_codec"
echo "Audio Bitrate: $audio_bitrate"
echo "Resolution: $res"
echo

# Check if files have audio streams
file1_has_audio=$(ffprobe -v error -select_streams a:0 -show_entries stream=index -of csv=p=0 "$file1" 2>/dev/null)
file2_has_audio=$(ffprobe -v error -select_streams a:0 -show_entries stream=index -of csv=p=0 "$file2" 2>/dev/null)

echo "File1 has audio: $([ -n "$file1_has_audio" ] && echo "YES" || echo "NO")"
echo "File2 has audio: $([ -n "$file2_has_audio" ] && echo "YES" || echo "NO")"

# Set default audio parameters if file1 has audio
if [ -n "$file1_has_audio" ] && [ -n "$audio_codec" ] && [ "$audio_codec" != "N/A" ]; then
    default_audio_params="-c:a $audio_codec -ar $ar -ac $ac -b:a $audio_bitrate"
    default_ar="$ar"
    default_ac="$ac"
    default_audio_codec="$audio_codec"
    default_audio_bitrate="$audio_bitrate"
else
    # Use sensible defaults if file1 has no audio
    default_audio_params="-c:a aac -ar 44100 -ac 2 -b:a 128k"
    default_ar="44100"
    default_ac="2"
    default_audio_codec="aac"
    default_audio_bitrate="128k"
fi

echo "Default audio params: $default_audio_params"
echo

# Process file2 based on its audio status
if [ -n "$file2_has_audio" ]; then
    echo "Processing file2 WITH audio..."
    # file2 has audio - normalize it using file1's video specs and audio specs
    ffmpeg -y -i "$file2" \
      -map 0:v:0 -map 0:a:0 \
      -c:v "$video_codec" -preset medium -crf 23 \
      -r "$fps" \
      -s "$res" \
      -pix_fmt "$pixfmt" \
      $default_audio_params \
      -video_track_timescale 90000 \
      -avoid_negative_ts make_zero \
      "file2_update.${file1_extension}"
else
    echo "Processing file2 WITHOUT audio - adding silent audio..."
    # file2 has no audio - add silent audio track
    ffmpeg -y -i "$file2" \
      -f lavfi -i "anullsrc=channel_layout=stereo:sample_rate=$default_ar" \
      -map 0:v:0 -map 1:a:0 \
      -c:v "$video_codec" -preset medium -crf 23 \
      -r "$fps" \
      -s "$res" \
      -pix_fmt "$pixfmt" \
      $default_audio_params \
      -shortest \
      -video_track_timescale 90000 \
      -avoid_negative_ts make_zero \
      "file2_update.${file1_extension}"
fi

# Process file1 based on its audio status
if [ -n "$file1_has_audio" ]; then
    echo "Processing file1 WITH audio..."
    # file1 has audio - just regenerate timestamps
    ffmpeg -y -i "$file1" \
      -map 0:v:0 -map 0:a:0 \
      -c copy \
      -video_track_timescale 90000 \
      -avoid_negative_ts make_zero \
      -fflags +genpts \
      "file1_update.${file1_extension}"
else
    echo "Processing file1 WITHOUT audio - adding silent audio..."
    # file1 has no audio - add silent audio track
    ffmpeg -y -i "$file1" \
      -f lavfi -i "anullsrc=channel_layout=stereo:sample_rate=$default_ar" \
      -map 0:v:0 -map 1:a:0 \
      -c:v copy \
      $default_audio_params \
      -shortest \
      -video_track_timescale 90000 \
      -avoid_negative_ts make_zero \
      -fflags +genpts \
      "file1_update.${file1_extension}"
fi

# Regenerate timestamps for file2 (second pass for safety)
ffmpeg -y -i "file2_update.${file1_extension}" \
  -c copy \
  -avoid_negative_ts make_zero \
  -fflags +genpts \
  "file2_update2.${file1_extension}"

# Create file list
printf "file 'file1_update.${file1_extension}'\nfile 'file2_update2.${file1_extension}'\n" > filelist.txt

# Concat with timestamp fixes
ffmpeg -y -f concat -safe 0 -i filelist.txt \
  -avoid_negative_ts make_zero \
  -fflags +genpts \
  -c copy \
  "$output_file"

# Clean up
rm -f "file2_update.${file1_extension}"
# rm -f "file2_update2.${file1_extension}"
rm -f "file1_update.${file1_extension}"
rm -f filelist.txt

echo "Done! Output saved as: $output_file"