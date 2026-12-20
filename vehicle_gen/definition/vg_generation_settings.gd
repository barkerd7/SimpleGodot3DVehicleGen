@tool
class_name VGGenerationSettings
extends Resource
## How much geometry to produce and how to cache it.

@export var random_seed: int = 1
## Scales every variation rule's range (0 = archetype defaults only).
@export_range(0.0, 2.0, 0.01) var variation_intensity: float = 1.0
## Let the seed pick a coordinated front, rear, window and trim theme. Off: the
## definition's own exterior values are used as written.
@export var design_themes: bool = true
## 0 = LOD0 (full), 1 = LOD1, 2 = LOD2.
@export_range(0, 2, 1) var lod: int = 0
@export var generate_lods: bool = false
@export_range(0.25, 2.0, 0.05) var geometry_detail: float = 1.0
@export var interior: bool = true
@export_range(0.25, 2.0, 0.05) var interior_detail: float = 1.0
@export var use_cache: bool = true
