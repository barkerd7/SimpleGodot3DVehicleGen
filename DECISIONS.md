# Decisions

Each entry gives the decision, the alternatives considered, the reasons, and the trade-offs.

## D1. Analytic body shape (profile curves + cross-section rule) instead of modular mesh pieces or SDF/voxel surfaces
- **Alternatives considered:**
  - Hand-modelled panel kits deformed per vehicle.
  - Marching cubes over a signed distance field.
  - Subdivision cages.
- **Why:** One continuous function `section_half(s)` gives every generator exact positions and normals anywhere on the body. Lamps, handles, glass, gaps, interior trim and the bed all fit any archetype with no per-vehicle coordinates (spec 7, "avoid fixed-coordinate systems"). It is deterministic, has no seams between panels, and has resolution-independent LODs.
- **Trade-off:** Some shapes are hard to express in the current row structure: deep concave intakes, sharp creases across the section, and wheel-arch lips with returns. Very boxy commercial bodies need the `rear_face_width` and `cab_height_ratio` extensions.

## D2. Procedural shaders instead of texture files
- **Alternatives considered:** CC0 PBR texture sets from Poly Haven or ambientCG.
- **Why:**
  - No downloads or licences are needed.
  - Any colour, finish and condition can be set by parameter.
  - Exported assets depend only on three shader files.
  - Condition wear can use geometric exposure (the vertex COLOR.r mask).
- **Trade-off:**
  - Fabric and leather detail is shader-pattern level, not scan level.
  - glTF export bakes to flat PBR values, so wear patterns are lost outside Godot.
  - Optional CC0 texture support is listed in ROADMAP.

## D3. Seeded named streams (FNV-1a + SplitMix64), salted by archetype
- **Alternatives considered:** A single `RandomNumberGenerator` that is advanced in order.
- **Why:**
  - Adding a draw in one subsystem must not change other subsystems (spec 11).
  - Seed N of a pickup should not share paint and rims with seed N of a sedan.
  - Plain FNV had weak avalanche on nearby seeds: 6 of 9 seeds picked white paint. The SplitMix64 finaliser fixed this.
- **Trade-off:** Bumping `GENERATOR_VERSION` (now 2) intentionally changes every vehicle and invalidates caches and regression references.

## D4. Condition never changes identity; damage comes from its own stream
- **Why:** A user who picks seed 42 and then switches to "abandoned" expects the same car, aged. Damage choices use the `condition` stream and `rng.keyed()` draws, so damage is also stable per seed.
- **Trade-off:** There are no condition-specific body deformations such as dents. See ROADMAP.

## D5. Shared, mirrored wheel mesh
- **Why:** One mesh is instanced four times, which reduces memory and export size (spec 14). Left-side wheels use a 180° node rotation instead of a negative scale, which keeps winding valid.
- **Damaged corners** (missing hubcap, flat tire) get their own cached variant.

## D6. Overall dimensions include the body's end bulge
- **Found by:** the generation bot. Bumper and face crown made vehicles up to about 0.25 m longer than declared.
- **Alternatives considered:** Tolerating the overshoot, or clamping the bulge.
- **Decision:** The loft is shortened by `end_bulge` so the bumper tips land exactly on `length`. Axle stations are taken from the bumper tips (`shape.front_axle_s()`).

## D7. Two-box bodies ignore `deck_front`
- **Why:** Hatchbacks, wagons and vans have no trunk deck. Validation now only checks the deck order for three-box and bed bodies.
- **Two-box detail:** The hatch's side edge falls with the centerline, so the backlight is a clean rounded rectangle.

## D8. Ergonomics drive seat placement
- **Rule:** Front seat station = `max(roof_front + 0.12, cowl + 0.9)`. The H-point uses the per-archetype `seat_height`.
- **Why:** Seat positions derived only from the roof line failed on short-hood, tall vehicles (vans, box truck) and on low coupes.
- **Checks:** The interior inspection bot checks reach, head clearance and forward view.

## D9. Bed and cargo modules as separate generators
- **Why:** The pickup bed and box-truck cargo box are added after the exterior by `VGBedGenerator`. The body generator only removes the bed cells.
- **Benefit:** New load modules (flatbed, dump, utility body) can be added without touching the shell code.

## D10. Visual regression by pixel threshold, with references committed to git
- **Alternatives considered:** Perceptual hashing, SSIM.
- **Why:** Renders are deterministic on one machine (0.00% difference on re-run). A simple changed-pixel fraction catches real changes and is easy to read in diff images.
- **Trade-off:** References are tied to a GPU and driver.

## D11. Design language as a layer above variation, not new variation rules
- **Alternatives considered:** more variation rules per archetype; one archetype per family.
- **Why:** Family identity (Japanese, American, European) moves many values together (hood length, greenhouse, corners, shoulders, grille and lamps). Independent random rules break that coherence. A resolver that maps a few 0..1 traits onto many values keeps vehicles coherent, and seed variation still applies on top.
- **Trade-off:** The trait-to-value mapping is hand-tuned in `VGDesignResolver`; new body values need a decision about which trait drives them.

## D12. Aesthetic ranges are wide and per class
- **Why:** The validator is there to catch broken proportions (a cartoon greenhouse, toy wheels, a tire far inside its arch), not to enforce one style. Ranges come from the reference catalog and period production dimensions with margin for seed variation.
- **Trade-off:** It will not flag a vehicle that is merely bland or slightly off; that is still a visual-review job.

## D13. Separate stream version from generator version
- **Why:** The overhaul changed geometry everywhere, which needs a new cache key, but a seed should still pick the same paint, rims and dimensions. `GENERATOR_VERSION` (3) keys caches and metadata; `STREAM_VERSION` (2) keys the random streams.
