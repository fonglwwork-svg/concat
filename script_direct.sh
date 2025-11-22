# Custom timing function
time_cmd() {
    local description="$1"
    shift
    echo "[$(date '+%H:%M:%S')] Starting: $description"
    local start=$(date +%s.%N)
    "$@"
    local end=$(date +%s.%N)
    local duration=$(awk "BEGIN {print $end - $start}")
    printf "[$(date '+%H:%M:%S')] Completed: $description (%.3f seconds)\n\n" "$duration"
}


output_file="$1"
file1="$2"
file2="$3"

# Extract file1's extension for output format
file1_extension="${file1##*.}"

echo "[$(date '+%H:%M:%S')] Check file1 has audio"
file1_has_audio=$(ffprobe -v error -select_streams a:0 -show_entries stream=index -of csv=p=0 "$file1" 2>/dev/null)
echo "[$(date '+%H:%M:%S')] Finish check file2 has audio"

# Get audio information with keys - ALWAYS use first audio stream
echo "[$(date '+%H:%M:%S')] Getting audio info..."
start_time=$(date +%s.%N)
audio_info=$(ffprobe -v error -select_streams a:0 \
  -show_entries stream=sample_rate,channels,codec_name,bit_rate \
  -of default=noprint_wrappers=1 "$file1")
end_time=$(date +%s.%N)
duration=$(awk "BEGIN {print $end_time - $start_time}")
printf "[$(date '+%H:%M:%S')] Audio info completed (%.3f seconds)\n\n" "$duration"


# Parse audio info with keys using cut
ar=$(echo "$audio_info" | grep "sample_rate=" | cut -d'=' -f2)
ac=$(echo "$audio_info" | grep "channels=" | cut -d'=' -f2)
audio_codec=$(echo "$audio_info" | grep "codec_name=" | cut -d'=' -f2)
audio_bitrate=$(echo "$audio_info" | grep "bit_rate=" | cut -d'=' -f2)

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


# Process file1 based on its audio status
if [ -n "$file1_has_audio" ]; then
    time_cmd "Processing file1 WITH audio" \
    ffmpeg -y -i "$file1" \
      -map 0:v:0 -map 0:a:0 \
      -c copy \
      -video_track_timescale 90000 \
      -avoid_negative_ts make_zero \
      -fflags +genpts \
      "temp_video1_timestamp.${file1_extension}"
else
    time_cmd "Processing file1 WITHOUT audio - adding silent audio" \
    ffmpeg -y -i "$file1" \
      -f lavfi -i "anullsrc=channel_layout=stereo:sample_rate=$default_ar" \
      -map 0:v:0 -map 1:a:0 \
      -c:v copy \
      $default_audio_params \
      -shortest \
      -video_track_timescale 90000 \
      -avoid_negative_ts make_zero \
      -fflags +genpts \
      "temp_video1_timestamp.${file1_extension}"
fi



# Create file list with timestamp
echo "[$(date '+%H:%M:%S')] Creating file list..."
echo echo "file temp_video1_timestamp.${file1_extension}\nfile '${file2}'\n"
printf "file temp_video1_timestamp.${file1_extension}\nfile '${file2}'\n" > filelist.txt
echo "[$(date '+%H:%M:%S')] File list created"
echo

# Concat with timestamp fixes using the time_cmd function
time_cmd "Final concatenation" \
ffmpeg -y -f concat -safe 0 -i filelist.txt \
  -avoid_negative_ts make_zero \
  -fflags +genpts \
  -c copy \
  "$output_file"