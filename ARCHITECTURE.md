# Architecture

The system has three independent layers (spec 5):

```
definitions (data)  ->  vehicle_gen (generation framework)  ->  generated assets
  .tres resources          VehicleBuilder + generators              Node3D / PackedScene / .glb
                                    |
                     vehicle_runtime (shaders only; the only dependency of exported assets)
```

- **Definition layer** (`vehicle_gen/definition/`): plain `Resource` classes. They hold no generation code.
- **Generation framework** (`vehicle_gen/`): turns a definition plus a seed into meshes and materials. It runs in the editor (`VGVehicleNode` is `@tool`), at runtime, or headless.
- **Runtime layer** (`vehicle_runtime/shaders/`): three shaders. These are surface (paint, plastics, fabrics, metals, wear), glass and lamp. An exported vehicle references nothing else; the test `export_roundtrip` enforces this.

## Definition resources

`VehicleDefinition` is the root. It holds the following sub-resources, all editable in the inspector:

| Resource | Contents |
|---|---|
| `VGDimensions` | Overall length, width, height, wheelbase, track, overhangs, ground clearance. These are overall values; body end bulges are included in `length`. |
| `VGBodyProfile` | Architecture (THREE_BOX, TWO_BOX, WAGON, PICKUP, VAN, BOX_TRUCK). Station fractions: hood, cowl, roof front/rear, deck. Heights, radii, crowns, tumblehome, pillar widths, bumper and face shapes, `cab_height_ratio`, `cab_width_ratio`. |
| `VGSurfaceDesign` | How the body surface is shaped (overhaul Phase 1 and 3): cross-section values per region (front fender, doors, rear quarter: rocker and belt tuck, widest-point height, flatness), fender swell and rear haunch, fender-top and deck shoulder sharpness, hood bulge and creases, feature lines (`VGFeatureLine`: ridge, shoulder or scallop with height, extent, depth, width, sharpness, fade), wheel-arch profile (circular, flattened, squared, flared, aero) and rolled lip. Old definitions get one built from the body profile (`from_body`), which reproduces the legacy look. |
| `VGDesignLanguage` | Optional design identity: family (Japanese, American, European), model year and 0..1 traits (0.5 = archetype as authored): greenhouse height, hood length, roof curvature, rear character, shoulder prominence, fender definition, corner treatment, hood character, surface complexity, aggressiveness, front character. `preset(family)` gives the family defaults. |
| `VGWheelSpec` | Tire size (width / aspect / rim inches), rim design (7 designs), spoke count, brakes, optional dual rear wheels. |
| `VGExteriorSpec` | Lamp styles, grille style, mirrors, handles, wipers, plates, badges, moldings, exhaust, mud flaps. |
| `VGInteriorSpec` | Seat rows and type (bucket/bench), seat height, dashboard layout, cluster, steering diameter, transmission, console, door trim. |
| `VGAppearance` | Paint colour and finish, trim colours, upholstery, `condition` (NEW, USED, NEGLECTED, ABANDONED). |
| `VGGenerationSettings` | Seed, LOD (0–2), interior on/off, cache, `variation_intensity`. |
| `VGVariationRule[]` | Controlled ranges and choices that a seed applies (see `VGVariation`). |

Archetypes are authored in code in `VGArchetypes`. They are saved as `.tres` files in `definitions/archetypes/` by `tools/save_archetypes.gd`. The app and tools load the `.tres` first, so re-save after editing archetype code.

## Build pipeline (`VehicleBuilder.build_with_report`)

1. `VGRng(seed, archetype_id)` provides named independent streams. Each stream is FNV-1a plus a SplitMix64 finaliser, keyed with the stream version (`VGRng.STREAM_VERSION`, 2). `GENERATOR_VERSION` (now 3) only marks cache keys and asset metadata, so a geometry change does not change which vehicle a seed picks. Changing one subsystem's draws does not reshuffle others.
2. `VGVariation.resolve` copies the definition and resolves it in stages:
   - identity: `VGDesignResolver.apply_shape` turns the design language (if any) into package, body and surface values (proportions, then surfaces);
   - variation: the flat variation rules (dimensions, paint, rims and so on) using the "variation" streams;
   - components: `VGDesignResolver.apply_components` picks family-typical grille, lamps, trim and bumpers from the "design" stream;
   - the design field is then cleared, so the build sees plain values. The design layer applies even at variation intensity 0.
3. `VGBuildContext` computes everything shared once per build:
   - the `VGBodyShape`;
   - wheel positions, floor height, seat stations and H-point;
   - driver side;
   - the material set from `VGMaterialLibrary`;
   - the `VGDamagePlan` for the condition.
4. Generators each fill a `VGMeshBuilder` (multi-surface, one surface per material slot):
   - `VGBodyGenerator`: the shell, glass, pillars, panel gaps, wheel arches, door cut lines and broken-window shards.
   - `VGExteriorGenerator`: lamps, grille, bumpers, mirrors, handles, wipers, plates, badges and moldings. It positions everything from body-shape queries, so it adapts to every archetype.
   - `VGBedGenerator`: the pickup bed, or for a chassis cab (box truck) the exposed chassis and cargo box. A chassis-cab body shell ends at `s_cab_end` behind the cab.
   - `VGWheelGenerator`: tire, rim, brake and hubcap. One shared mesh is instanced four times; mirroring is done by node rotation. Damaged variants are separate.
   - `VGInteriorGenerator`: floor, dashboard, cluster, steering, pedals, console, seats, door trims, headliner, visors, mirror and pillar trims.
5. Meshes are committed with materials. The root node gets metadata: archetype, seed, generator version, fingerprint, damage, and a report with triangles and stage timings.

`VehicleBuilder.build_lod_group` builds LOD0–2 under one root with visibility ranges.

## Body shape model (`VGBodyShape`)

The body is analytic, not a fixed mesh.

- **Profile curves.** Longitudinal curves (`VGProfileCurve`: straight knots joined by tangent arcs) give:
  - centerline top, greenhouse side, shoulder, beltline and bottom;
  - plan-view width.
- **Cross-section.** `section_half(s)` computes the half cross-section at any station s:
  - rows from rocker to crown (16 lower-body rows, then the belt, shoulder, side-glass and crown rows), through tumblehome, belt, shoulder and greenhouse;
  - it includes plan rounding, character line, bumpers and arch flares;
  - results are memoized.
- **End faces.** End faces (`face_point`, `project_end`) bulge out past the loft ends. The loft is shortened by `end_bulge` so the overall length still matches the definition.
- **Queries used by component generators:**
  - `sample(s, row, side)`, which returns position and normal;
  - `top_point(s, y)`, `half_width_at(s, z)`, `row_at_height`;
  - `face_point` / `project_end`;
  - `front_axle_s()` / `rear_axle_s()`.

Because of this, every component adapts to any body without hardcoded coordinates.

### Surface regions, feature lines and arches (overhaul)

- **Regions.** The side is split at the front door line (`s_reg_front`) and the rear door trailing edge (`s_reg_rear`), blended over `REGION_BLEND` (0.22 m). `region_weights(s)` blends the per-region values of `VGSurfaceDesign`.
- **Section shape.** The lower body is a superellipse from rocker to the widest point (exponent 2 to 5 with flatness), then a power curve up to the belt. Rows are resampled so feature lines land on grid rows (`_resample_lines`), which keeps creases crisp at a fixed vertex count.
- **Feature lines** (`_line_offset`) push the surface in or out across a band; SHOULDER lines also tuck the surface above them through the side glass.
- **Swells** (`swell_at`) widen the body around each arch; the body width budget subtracts the maximum swell so the overall width is kept.
- **Hood.** `hood_weight(s)` confines the bulge and creases to the hood, from `s_hood` to just ahead of the cowl.
- **Arches.** Each arch is a superellipse outline (`r` horizontal, `rz` vertical, exponent `n`), per `VGSurfaceDesign.arch_profile`. `arch_point`, `arch_distance` and `arch_bottom_z` are used by the body cut, the flare, the liners and the rear door line. `arch_lip` rolls the cut edge inward.
- **Window corners.** Glass cells follow the grid, so `VGBodyGenerator._emit_dlo_corners` rounds the top corners of each side window run with small black fillets lying just under the skin.

### Aesthetic validation

`VGAesthetics.evaluate(def)` returns proportion metrics (greenhouse and belt ratio, dash-to-axle, wheel diameter over height, arch gap, overhang balance, track fitment, width over height) and the ones outside the range for the vehicle's class (car, sport, SUV, pickup, utility). `VehicleDefinition.validate()` stays the hard buildability check; this is the softer "does it look like a car" check, run by the `aesthetics` test over batches of seeds.

### Coordinate frames

- **Body frame:** s = metres from the front loft end, y = lateral (+ is right), z = height above ground.
- **Vehicle frame (node space):** X right, Y up, **−Z forward**; z = s − L/2.
- **Wheels** are indexed FL, FR, RL, RR. Left is −X.
- **Godot front faces are clockwise.** Use `VGMeshBuilder.add_tri_facing(slot, a, b, c, outward)` to orient triangles from a known outward direction instead of by vertex order. The winding test checks this for every archetype.

## Materials

`VGMaterialLibrary.get_materials(appearance, wheel_spec)` creates one material per semantic slot, for example `paint`, `chrome`, `tire`, `upholstery`, `lamp_lens` and `glass_ws`. Results are cached per appearance (condition included), so vehicles with the same look share materials.

- `vg_surface.gdshader` provides surface kinds (paint, metal, plastic, rubber, fabric, leather, carpet) and patterns (grain, stitching, perforation, ribs). It also handles clearcoat and anti-aliased metallic flake.
- Condition is expressed through the `dirt`, `wear` (short scratches), `fade` and `rust` parameters. Rust and dirt are biased low and to exposed areas via vertex COLOR.r, the exposure mask that generators write.
- The glass shader draws a procedural crack (`crack_center`, `crack_radius`) for a cracked windshield.
- `VGExporter.export_gltf` bakes these shader materials to `StandardMaterial3D` PBR values, because glTF has no custom shaders.

## Condition and damage

Condition never changes a vehicle's identity: paint, shape and parts are the same at every condition. Only surface parameters change, plus a damage plan drawn from its own "condition" stream.

`VGDamagePlan` rolls per-level odds for:
- missing antenna, front plate, mirror (replaced by a stub), wipers, hubcaps;
- broken head- or taillight (reflector plus jagged lens shards);
- a flat tire (the wheel drops `FLAT_DROP`);
- a cracked windshield;
- a smashed side window (frame shards);
- a torn seat (foam plus a flap).

## Caching and export

- `VGCache` stores built vehicles as `.scn` in `generated/cache/`. The key is a hash of generator version, archetype, resolved definition fingerprint (which covers components, materials and LOD) and seed.
- `VGExporter`:
  - `export_scene`: a self-contained PackedScene;
  - `export_package`: the scene, mesh `.res` files (the wheel mesh saved once), the resolved definition `.tres` and a `manifest.json`;
  - `export_gltf`: a `.glb`.

## Tools and preview

- `VGStudio` provides identical lighting for the app, screenshots and regression renders.
- `VGShotList` holds standard cameras derived from vehicle dimensions: 7 exterior (front_34, rear_34, front, rear, side, wheel_close, top), 7 interior (driver, passenger, dashboard, steering, door_panel, rear_cabin, cargo) and 2 wireframe views.
- `VGShotRenderer` is used by all windowed tools.
- See [TESTING.md](TESTING.md) for the tool list.
