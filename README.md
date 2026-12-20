# Procedural Vehicle Generator (Godot 4.7)

A data-driven framework that generates complete road vehicles, with an exterior, a detailed interior, wheels and materials, from configurable definitions and a seed. Thirteen archetypes are included: sedan, compact sedan, full-size sedan, hatchback, wagon, coupe, sports car, SUV, compact SUV, full-size SUV, pickup (open bed), van and box truck. Bodies are shaped by a surface-design layer (regional cross-sections, fender swells, character lines, wheel-arch profiles) and a design language (Japanese, American or European families) tuned against a catalogue of 1998-2008 production cars. Every vehicle can be generated in four condition states, from new to abandoned. Results can be exported as standalone Godot scenes or glTF 2.0.

Everything is procedural. There are no imported meshes and no texture files: surfaces come from runtime shaders driven by material parameters.

## Quick start

1. Open the folder in Godot 4.7 (Forward+). The main scene is `scenes/preview/vehicle_preview.tscn`, which is the authoring app.
2. Press **F5**. In the app you can:
   - pick an archetype and a seed, or press **R** for a random seed;
   - change dimensions, body profile, components, colours, finish and condition. Sliders cover a sensible range around the archetype; type into the number box to go beyond it, and press ↺ to reset one value. Edits stay valid: changing one value moves the values that depend on it (for example, shortening the car shortens the wheelbase), and the line at the bottom of the panel says what was adjusted or limited;
   - start **running traffic** from the Traffic section: a road where newly generated vehicles drive past without end. Set lanes each way, one- or two-way, classes (all, cars only, or the current type with your edits), variation, speed, gap, detail level and the number of build threads. Vehicles are built on background threads and freed when they leave the road, so it can run for thousands of vehicles with flat memory;
   - press **G** to regenerate. The **Compare 9** section shows a labelled 3×3 grid: either 9 seeds of the current type (with your edits) or 9 different classes. It has its own Variation slider; **Next 9** steps the seeds and **Shuffle classes** picks 9 classes at random. **Back to editing** (or **G**) returns to the single vehicle.
3. Camera controls:
   - drag to orbit, right-drag to pan, scroll to zoom;
   - **F** toggles free-fly;
   - keys **1–7** jump to the standard views.
4. Other actions in the app:
   - **Save config / Load config** writes and reads `res://generated/configs/*.tres`;
   - **Export** writes a scene package and a `.glb` to `res://generated/exports/`.

To use a generated vehicle in your own scene, either:
- add a `VGVehicleNode`, assign a `VehicleDefinition` (for example `definitions/archetypes/suv.tres`) and a seed. It builds in the editor and at runtime.
- or, from code: `var car := VehicleBuilder.build(load("res://definitions/archetypes/sedan.tres"), 42)`.

## Command line

Set `G` to your Godot 4.7 executable.

| Task | Command |
|---|---|
| Unit / integration tests | `G --headless --path . -s res://tests/run_tests.gd` |
| Visual regression | `G --path . -s res://tools/vehicle_regression_test.gd` (`-- approve=1` to accept) |
| Batch variations + grid | `G --path . -s res://tools/batch_generation_test.gd -- archetypes=all count=9` |
| Fuzz / stress bot | `G --headless --path . -s res://tools/vehicle_generation_bot.gd` |
| Interior inspection | `G --path . -s res://tools/interior_inspection_bot.gd` |
| Benchmark | `G --headless --path . -s res://tools/benchmark.gd` |
| Export all archetypes | `G --headless --path . -s res://tools/export_all.gd` |
| Screenshots of one vehicle | `G --path . -s res://tools/vehicle_shots.gd -- archetype=van seed=3 condition=used sheet=1` |
| Re-save archetype .tres | `G --headless --path . -s res://tools/save_archetypes.gd` |
| Design-review renders (5 views + sheet) | `sh tools/design_review.sh sedan 1 overhaul/review [family=european]` |
| Proportion metrics per archetype | `G --headless --path . -s res://tools/aesthetics_report.gd -- seeds=20` |
| Regression review sheet | `G --headless --path . -s res://tools/regression_sheet.gd` |
| Showcase film, cut to the beat (writes `test_output/showcase/vehicle_showcase.mp4`) | `bash tools/render_showcase.sh [music.mp3]` (Git Bash + FFmpeg; or open `scenes/showcase/vehicle_showcase.tscn` and press F6) |
| Pick the showcase cast | `G --path . -s res://tools/showcase_pick.gd -- [only=sedan] [reject=sedan:12,van:4]` |

| Build the optional C++ kernel (faster builds) | `native\build.bat` (needs Visual Studio C++ tools; without it the GDScript version runs) |

Windowed tools render images, so they need a GPU. Output goes to `test_output/`, which git ignores.

## Documentation

- [ARCHITECTURE.md](ARCHITECTURE.md): subsystems, data flow, coordinate frames.
- [TESTING.md](TESTING.md): every test and tool, how to run them, latest results.
- [DECISIONS.md](DECISIONS.md): significant design choices and the alternatives considered.
- [ROADMAP.md](ROADMAP.md): planned and deferred capabilities.
- [CREDITS.md](CREDITS.md): external resources and licensing.

## License

MIT. See [LICENSE](LICENSE).
