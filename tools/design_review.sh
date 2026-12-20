#!/bin/sh
# Design-review renders (body surfaces): elevated front 3/4, raking side,
# rear 3/4, front, with and without exterior parts.
#   tools/design_review.sh <archetype> <seed> <out dir under test_output> [extra args]
G=${G:-/g/Godot/Godot_v4.7.1-stable_win64.exe}
A=$1; S=$2; O=$3; shift 3
SH="custom@3.4|2.3|-4.4@0|0.55|-0.6@34,custom@5.2|0.95|-0.4@0|0.6|0@42,custom@-3.4|1.7|4.4@0|0.6|0.6@34,custom@0|1.1|-7.0@0|0.65|0@28,custom@0|1.2|7.0@0|0.7|0@28"
cd "$(dirname "$0")/.." || exit 1
timeout 200 "$G" --path . -s res://tools/vehicle_shots.gd -- archetype=$A seed=$S novar=1 out=res://test_output/$O shots="$SH" sheet=1 "$@" > /dev/null 2>&1
