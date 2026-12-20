@tool
class_name VGFeatureLine
extends Resource
## One character line on the body side (spec overhaul 3.3).
##
## A feature line is not a strip glued onto the skin: it displaces the lower
## body cross-section around a height that runs along the car, so the
## surfaces on either side change with it.
##
##   RIDGE     a raised line (door crease, fender line). Soft = rolled,
##             sharp = a crisp peak.
##   SHOULDER  the surface above the line steps inward (tumbles in) with a
##             small ridge on the line itself: an upper shoulder line.
##   SCALLOP   a concave band with a crisp upper edge and a broad lower
##             fade: lower-door sculpting.
##
## Heights are fractions between the body bottom (0) and the beltline (1) at
## that station, so a line follows the body when the proportions change.
## Stations are fractions of the overall length.

enum Kind { RIDGE, SHOULDER, SCALLOP }

@export var kind: Kind = Kind.RIDGE
## Height (0 = body bottom, 1 = beltline) where the line starts.
@export_range(0.0, 1.0, 0.01) var height_start: float = 0.8
## Height where it ends (a rising line makes a wedge).
@export_range(0.0, 1.0, 0.01) var height_end: float = 0.8
@export_range(0.0, 1.0, 0.005) var s_start: float = 0.0
@export_range(0.0, 1.0, 0.005) var s_end: float = 1.0
## Length over which the line fades in and out at its ends.
@export_range(0.0, 1.5, 0.01, "suffix:m") var fade: float = 0.3
## Displacement at the line (positive = outward).
@export_range(0.0, 0.03, 0.0005, "suffix:m") var depth: float = 0.006
## Vertical half-width of the region the line influences.
@export_range(0.005, 0.2, 0.001, "suffix:m") var width: float = 0.035
## 0 = rolled and soft, 1 = crisp.
@export_range(0.0, 1.0, 0.01) var sharpness: float = 0.5


static func make(k: Kind, h0: float, h1: float, s0: float, s1: float, d: float, w: float, sharp: float, fade_m: float = 0.3) -> VGFeatureLine:
	var f: VGFeatureLine = VGFeatureLine.new()
	f.kind = k
	f.height_start = h0
	f.height_end = h1
	f.s_start = s0
	f.s_end = s1
	f.depth = d
	f.width = w
	f.sharpness = sharp
	f.fade = fade_m
	return f
