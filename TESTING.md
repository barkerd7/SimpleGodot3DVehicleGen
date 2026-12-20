# Testing

All commands run from the project folder. `G` is the Godot 4.7.1 executable.

## 1. Automated test suite: `tests/run_tests.gd`

```
G --headless --path . -s res://tests/run_tests.gd [-- only=determinism,conditions]
```

The suite writes `test_output/test_results.json` and exits 1 on any failure.

| Test | What it proves |
|---|---|
| profile_curve | Curves hit their end values, fillets round corners, straight runs stay straight, no overshoot on monotone profiles. |
| rng_streams | Streams are independent and reproducible; different seeds differ; the stable hash is stable. |
| definitions_load | Every archetype `.tres` exists, loads, and has its sub-resources and matching id. |
| definition_validation | Every archetype validates; an invalid definition is reported. |
| mesh_validity | All parts exist; index counts valid and in range; per-vertex unit normals and UVs; finite values; sane bounds. |
| winding_and_normals | For every archetype and surface (glass excluded), over 97% of triangles wind consistently with their normals. |
| materials_assigned | Every surface has a material. |
| determinism | Same definition and seed give identical geometry hash and fingerprint. |
| seed_variation | Different seeds give different vehicles (at least 4 unique of 5). |
| variation_isolation | Changing one variation rule doesn't alter unrelated features (length, paint, rims). |
| wheel_alignment | Every archetype: wheels touch the ground, are centred in arches that clear the tire, stay within body width and clear the inner well. |
| interior_consistency | Every archetype: seats fit the cabin width, head clearance, dash between cowl and seats, floor above ground clearance, rear seat behind the front (0.5 m; 0.38 m on 2-door cars) and inside the cabin, no interior vertex above the roof skin (8 mm tolerance). |
| lod_reduction | Triangle counts decrease per LOD; LOD2 is under half of LOD0. |
| cache_roundtrip | Key is stable and changes with seed, definition and LOD; the second build comes from cache with identical geometry. |
| export_roundtrip | Exported scene reloads with identical geometry and no generator-script dependencies. |
| scene_instantiation | Preview scene loads; `VGVehicleNode` builds on ready and rebuilds on a seed change. |
| all_archetypes | All 13 archetypes over several seeds produce substantial geometry (over 20k triangles) in under 5 s. |
| conditions | Dirt increases with condition, inside and out. No damage when NEW. Damage is deterministic per seed. At least 9 of 10 abandoned seeds are damaged. Body shape is identical between NEW and ABANDONED. |
| edit_constraints | Every preview-app slider of every archetype, driven past both ends, leaves a valid definition. |
| aesthetics | Every archetype resolved over 20 seeds stays inside its class's proportion ranges (`VGAesthetics`), and a deliberately broken definition (low belt, toy wheels) is flagged. |
| batch_coherence | 30 seeds per archetype stay within 12% of the authored length, width, height and wheelbase, and give at least 25 distinct vehicles. |

**Latest result (2026-12-14): 21/21 pass.**

## 2. Visual regression: `tools/vehicle_regression_test.gd` (windowed)

```
G --path . -s res://tools/vehicle_regression_test.gd              # compare
G --path . -s res://tools/vehicle_regression_test.gd -- approve=1  # accept current renders
```

The test renders eight shots (front_34, rear_34, side, front, rear, elevated_34, driver, dashboard) for:
- every archetype at seed 1, variation off, NEW;
- one ABANDONED sedan.

That is 112 images, compared with the approved references in `tests/reference/`.

A shot fails if more than 2% of sampled pixels differ by more than 12% in any channel. Failures write red-highlighted diff images to `test_output/regression/diff/`.

Approve new references only after you have looked at them. Approving is how intended visual changes are accepted.

**Latest result:** 112/112 pass. A re-run on the same machine differs by under 0.01% of pixels. References were re-approved 2026-12-14 at generator v3 (again after the second pass), after inspecting the overhauled bodies on a contact sheet (`tools/regression_sheet.gd`).

## 3. Tools

| Tool | Purpose | Latest result |
|---|---|---|
| `tools/batch_generation_test.gd -- archetypes=all count=20 [norender=1]` | N seeds per archetype across conditions: validity, uniqueness, build time, triangles, contact-sheet grid. Writes `test_output/batch/`. | 160 vehicles: all valid, 160 unique definitions, 20/20 distinct paints per archetype. |
| `tools/vehicle_generation_bot.gd -- seeds=12 fuzz=6` | Stress and fuzz: seeds × conditions × LODs plus randomly perturbed definitions. Checks empty parts, NaN, missing materials, envelope vs declared dimensions, wheels on ground, rebuild determinism. | 141 builds, 0 failures. It found and drove the fix for overall length overshoot (end bulges). |
| `tools/interior_inspection_bot.gd` | Interior sheet per archetype plus ergonomic checks: steering reach, head clearance ≥ 5 cm, pedals ahead of the seat, forward view over the dash, seat inside the trim. | 8/8 pass. Coupe seat height was lowered to 0.18 m after a head-clearance failure. |
| `tools/benchmark.gd -- runs=5` | Median build time per stage, triangles and surfaces per archetype and LOD. Cache hit cost. | See table below. |
| `tools/export_all.gd` | Package, LOD scene and glTF for every archetype; re-imports each glTF. | 8/8 ok. The .glb files are 2.7–3.6 MB with 36–39 materials. |
| `tools/vehicle_shots.gd` | Any standard or custom camera, any archetype, seed or condition; contact sheets; `hide=` parts. | Used for visual inspection. |
| `tools/design_review.sh <arch> <seed> <dir> [args]` | Five design-review cameras (elevated front ¾, raking side, rear ¾, front, rear) plus a sheet, variation off. Extra args: `family=` japanese, american or european, `legacy_surface=1`, `surface_scale=3` (exaggerates surfaces to check them in clay). | Used for every overhaul phase. |
| `tools/aesthetics_report.gd -- seeds=20` | Proportion metrics per archetype and any out-of-range seeds. | 13 archetypes, 0 violations. |
| `tools/regression_sheet.gd [-- archetypes=... out=...]` | Contact sheet of the approved references, one row per archetype and one column per exterior view. | The overhaul review set. |
| `tools/showcase_pick.gd -- [seeds=60 only=... reject=class:seed,...]` | Scores seeds per class (proportions, fender clearance, mesh faults), keeps the most varied trio, writes `definitions/showcase/` and review sheets. Faults it cannot measure are rejected by eye; rejects are stored in `picks.json`. | 39 vehicles approved for the showcase film. |
| `tools/generation_inspector.gd -- [only=... seeds=1-16 out=...]` | Measures visible defects per class and seed (windows, seams, folds, lamps, stance, badges, cabin parts outside the skin), writes `test_output/inspection/<out>/report.json`. `render=van:37,...` (windowed) makes a 6-view sheet per vehicle; `views=` for single or custom views. | Flags the seeds rejected by eye for cracks and bad rear windows. |
| `tools/realism_probe.gd -- [only=... seeds=1-4 out=...]` | Measures the built body (angles, shares, glass height, how far the sides bow) and sets it against real vehicles in `docs/reference/real_vehicles.json`. `render=sedan:1,... mode=paint\|clay\|zebra` (windowed) makes flat and long-lens views; zebra shows breaks in the surface. | Run on all 13 classes, seeds 1-4. |

### Benchmark (2026-12-13, Ryzen 7 3800X + RTX 3060, fresh builds, median of 3)

| archetype | LOD0 ms | LOD2 ms | LOD0 tris | LOD2 tris | surfaces |
|---|---|---|---|---|---|
| sedan | 976 | 674 | 100,930 | 48,112 | 76 |
| hatchback | 785 | 550 | 93,304 | 45,088 | 72 |
| wagon | 851 | 554 | 104,786 | 49,824 | 77 |
| coupe | 696 | 441 | 96,454 | 46,904 | 77 |
| suv | 648 | 401 | 102,558 | 50,440 | 72 |
| pickup | 545 | 357 | 94,094 | 45,990 | 72 |
| van | 662 | 439 | 110,716 | 55,908 | 72 |
| box_truck | 561 | 367 | 102,966 | 50,636 | 76 |

A cached instance loads in about 10 ms. The exterior stage takes about half of the build time, mostly lamp units wrapping the body corners. Lamp projection was later optimised by memoizing and snapping body queries.

## 4. Visual inspection procedure

Every visual change gets inspected in renders, not only in tests:

1. Make a shot sheet: `tools/vehicle_shots.gd -- archetype=X seed=N sheet=1`, or the batch grid for many seeds.
2. Look at the exterior three-quarter views, side, driver view, dashboard and rear cabin. Check in particular:
   - panel continuity and lamp layering;
   - geometry poking through the roof or glass;
   - z-fighting.
3. For condition work, render all four conditions of the same seed side by side.
4. Run the regression test. If the change is intended, approve and commit the references together with the code.

## Known test gaps

- Regression references are machine- and driver-specific. On a different GPU, re-approve once before you rely on comparisons.
- The ergonomic checks use simplified 95th-percentile body measurements, not a full manikin.
