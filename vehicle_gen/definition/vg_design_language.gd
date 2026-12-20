@tool
class_name VGDesignLanguage
extends Resource
## A vehicle's design language (overhaul section 4): the stylistic layer
## above the archetype.
##
## The archetype fixes the package (what kind of vehicle, its structural
## constraints). The design language decides how it is styled. Every value is
## 0..1 with 0.5 = the archetype as authored, so a language is a coherent set
## of *deltas*, never a second set of absolute dimensions. VGDesignResolver
## turns it into concrete body, surface and component values, coupling the
## traits that belong together (crisp corners come with taut flanks and a
## defined shoulder; a long hood with a rearward cabin; a bold grille with a
## formal rear).
##
## Families are broad reference categories drawn from the reference photos,
## not rigid stereotypes.

enum Family { NEUTRAL, JAPANESE, AMERICAN, EUROPEAN }

@export var family: Family = Family.NEUTRAL
@export_range(1998, 2006, 1) var model_year: int = 2003

@export_group("Proportions")
## Side-glass height: higher = lower beltline and a taller, airier greenhouse.
@export_range(0.0, 1.0, 0.01) var greenhouse_height: float = 0.5
## 0 = short sloping hood, cab-forward; 1 = long hood, cabin set back.
@export_range(0.0, 1.0, 0.01) var hood_length: float = 0.5
## 0 = formal flat roof with upright pillars; 1 = one continuous arch.
@export_range(0.0, 1.0, 0.01) var roof_curvature: float = 0.5
## 0 = soft, low, rounded tail; 1 = formal high square deck.
@export_range(0.0, 1.0, 0.01) var rear_character: float = 0.5

@export_group("Body")
@export_range(0.0, 1.0, 0.01) var shoulder_prominence: float = 0.5
## Fender swell, haunch and arch flare.
@export_range(0.0, 1.0, 0.01) var fender_definition: float = 0.5
## 0 = round, soft radii; 1 = crisp, tight radii and taut flat panels.
@export_range(0.0, 1.0, 0.01) var corner_treatment: float = 0.5
## 0 = smooth dome hood; 1 = flat hood with creases and a power dome.
@export_range(0.0, 1.0, 0.01) var hood_character: float = 0.5
## Number and strength of character lines.
@export_range(0.0, 1.0, 0.01) var surface_complexity: float = 0.5
## Lower nose and stance, more wedge, bigger wheels.
@export_range(0.0, 1.0, 0.01) var aggressiveness: float = 0.5

@export_group("Components")
## 0 = a small grille between the lamps; 1 = a bold, large chrome grille.
@export_range(0.0, 1.0, 0.01) var front_character: float = 0.5


static func preset(f: Family) -> VGDesignLanguage:
	var l: VGDesignLanguage = VGDesignLanguage.new()
	l.family = f
	match f:
		Family.JAPANESE:
			# Camry, Accord, Altima, I30, Sonata, Elantra: restrained, balanced,
			# cab-forward, arched roof, small grille between swept lamps.
			l.greenhouse_height = 0.65; l.hood_length = 0.25; l.roof_curvature = 0.8; l.rear_character = 0.55
			l.shoulder_prominence = 0.35; l.fender_definition = 0.35; l.corner_treatment = 0.4
			l.hood_character = 0.3; l.surface_complexity = 0.45; l.aggressiveness = 0.45; l.front_character = 0.2
		Family.AMERICAN:
			# Century, Crown Victoria, Town Car, Taurus, Grand Am: soft volumes
			# or formal boxes, longer hoods, bold chrome grilles, moldings.
			l.greenhouse_height = 0.55; l.hood_length = 0.72; l.roof_curvature = 0.25; l.rear_character = 0.8
			l.shoulder_prominence = 0.2; l.fender_definition = 0.4; l.corner_treatment = 0.2
			l.hood_character = 0.55; l.surface_complexity = 0.2; l.aggressiveness = 0.35; l.front_character = 0.85
		Family.EUROPEAN:
			# A4, 5 Series, X-Type, S40: taut surfaces, crisp shoulder line,
			# haunch over the rear wheel, lower greenhouse, longer hood.
			l.greenhouse_height = 0.25; l.hood_length = 0.72; l.roof_curvature = 0.55; l.rear_character = 0.55
			l.shoulder_prominence = 0.9; l.fender_definition = 0.8; l.corner_treatment = 0.85
			l.hood_character = 0.75; l.surface_complexity = 0.75; l.aggressiveness = 0.65; l.front_character = 0.5
	return l


static func family_from_name(n: String) -> Family:
	match n.to_lower():
		"japanese", "jp", "asian":
			return Family.JAPANESE
		"american", "us":
			return Family.AMERICAN
		"european", "eu", "euro":
			return Family.EUROPEAN
	return Family.NEUTRAL
