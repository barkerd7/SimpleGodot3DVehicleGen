@tool
class_name VGExteriorSpec
extends Resource
## Exterior component configuration. Components place themselves from body
## queries (VGBodyShape) using these semantic parameters, never fixed coordinates.

enum HeadlightStyle { WRAPAROUND, RECTANGULAR, ROUND_TWIN, SLIM }
enum TaillightStyle { WRAPAROUND, HORIZONTAL_BAR, VERTICAL, ROUND, TRIANGLE }
enum GrilleShape { RECTANGLE, TRAPEZOID, OVAL, SPLIT }
enum GrilleStyle { HORIZONTAL_BARS, MESH, VERTICAL_BARS, EGG_CRATE, SLOT }
enum BumperStyle { BODY_COLOR, BLACK_PLASTIC, CHROME }
enum MirrorStyle { DOOR, SAIL, TRUCK }
enum HandleStyle { PULL_BAR, FLAP, FLUSH }

@export var headlight_style: HeadlightStyle = HeadlightStyle.WRAPAROUND
@export_range(0.1, 0.7, 0.01, "suffix:m") var headlight_width: float = 0.42
@export_range(0.04, 0.3, 0.005, "suffix:m") var headlight_height: float = 0.11
## How much lower (+) or higher (-) the inner end is than the outer end, as a share of the height.
@export_range(-0.6, 0.6, 0.01) var headlight_taper: float = 0.25
@export var taillight_style: TaillightStyle = TaillightStyle.WRAPAROUND
@export_range(0.1, 0.8, 0.01, "suffix:m") var taillight_width: float = 0.40
@export_range(0.04, 0.4, 0.005, "suffix:m") var taillight_height: float = 0.12
@export_range(-0.6, 0.6, 0.01) var taillight_taper: float = 0.15
@export var grille_shape: GrilleShape = GrilleShape.RECTANGLE
@export var grille_style: GrilleStyle = GrilleStyle.HORIZONTAL_BARS
@export_range(0.2, 1.4, 0.01, "suffix:m") var grille_width: float = 0.72
@export_range(0.04, 0.5, 0.005, "suffix:m") var grille_height: float = 0.13
@export var grille_chrome_surround: bool = true
@export var lower_intake: bool = true
@export var headlight_surround: bool = false
## Projector low beam instead of an open reflector.
@export var projector_lamps: bool = false
## Red panel joining the tail lamps across the boot lid.
@export var rear_garnish: bool = false
## Lower body: 0 painted, 1 black plastic, 2 grey plastic.
@export_range(0, 2) var cladding: int = 0
@export_range(0.05, 0.3, 0.01, "suffix:m") var cladding_height: float = 0.15
@export var bumper_style: BumperStyle = BumperStyle.BODY_COLOR
@export var rub_strips: bool = true
@export var side_molding: bool = true
@export var mirror_style: MirrorStyle = MirrorStyle.DOOR
@export var handle_style: HandleStyle = HandleStyle.PULL_BAR
@export var chrome_window_trim: bool = false
## Minivan sliding rear doors: straight rear door edge at the extra pillar
## and an exposed track groove under the rear quarter glass.
@export var sliding_door: bool = false
@export var wipers: bool = true
@export var antenna: bool = true
@export var license_plates: bool = true
## 0 fender mast, 1 short roof whip, 2 roof fin, 3 hidden in the glass.
@export_range(0, 3) var antenna_style: int = 1
## Covered spare wheel on the tailgate; the plate moves to the bumper.
@export var spare_wheel: bool = false
@export var roof_rails: bool = false
@export var running_boards: bool = false
@export var exhaust_tips: int = 1
@export var mud_flaps: bool = false
@export var badges: bool = true
@export var fog_lights: bool = false
@export var side_markers: bool = true
