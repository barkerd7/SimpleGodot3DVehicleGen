#!/bin/bash
# Short form for Godot tool runs at idle priority with the editor-lock noise removed.
#   tools/g.sh [-h] <script> args...     (-h = headless)
G=${GODOT:-/g/Godot/Godot_v4.7.1-stable_win64.exe}
H=""; [ "$1" = "-h" ] && { H="--headless"; shift; }
S=$1; shift
timeout ${T:-280} bash "$(dirname "$0")/lowrun.sh" "$G" $H --path . -s "res://$S" -- "$@" 2>&1 | grep -vE "vg_native|GDExtension|^Godot|^$|Vulkan|D3D12|OpenGL"
