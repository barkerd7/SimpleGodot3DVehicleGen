#!/usr/bin/env bash
# Renders the showcase film to test_output/showcase/vehicle_showcase.mp4
# (1080p60, one cut per beat). Needs Git Bash and ffmpeg.
#   bash tools/render_showcase.sh [music.mp3]
# The cuts follow BPM in vehicle_gen/showcase/vg_showcase.gd; the music starts on frame 0.
# Godot: set GODOT to the executable if it is not at the default path.
set -euo pipefail
MUSIC="${1:+$(realpath "$1")}"
cd "$(dirname "$0")/.."
GODOT="${GODOT:-/g/Godot/Godot_v4.7.1-stable_win64.exe}"
OUT=test_output/showcase
mkdir -p "$OUT"
# Movie Maker records at the project viewport size, so raise it for this run only.
[ -e override.cfg ] && { echo "override.cfg already exists; move it first"; exit 1; }
trap "rm -f override.cfg" EXIT
printf "[display]\nwindow/size/viewport_width=1920\nwindow/size/viewport_height=1080\n[editor]\nmovie_writer/video_quality=0.92\n" > override.cfg
bash tools/lowrun.sh "$GODOT" --path . --resolution 1920x1080 --fixed-fps 60 \
	--write-movie "$OUT/master.avi" res://scenes/showcase/vehicle_showcase.tscn
ffmpeg -v error -y -i "$OUT/master.avi" -an -c:v libx264 -preset slow -crf 18 \
	-vf "scale=in_range=pc:out_range=tv,format=yuv420p" -color_range tv -movflags +faststart "$OUT/vehicle_showcase_silent.mp4"
rm "$OUT/master.avi"
if [ -n "$MUSIC" ]; then
	ffmpeg -v error -y -i "$OUT/vehicle_showcase_silent.mp4" -i "$MUSIC" -map 0:v -map 1:a -c:v copy \
		-af "volume=-1dB" -c:a aac -b:a 256k -shortest -movflags +faststart "$OUT/vehicle_showcase.mp4"
else
	cp "$OUT/vehicle_showcase_silent.mp4" "$OUT/vehicle_showcase.mp4"
fi
ffprobe -v error -show_entries stream=codec_name,width,height,r_frame_rate,nb_frames,duration -of default=nw=1 "$OUT/vehicle_showcase.mp4"
