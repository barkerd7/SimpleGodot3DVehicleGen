# Roadmap

## Delivered (spec phases 0–8)
- Data-driven definitions with validation, variation rules and seeds.
- Analytic body shell with glass, pillars, gaps and arches.
- Exterior components, wheels (7 rim designs), and a full interior.
- Materials and condition (four levels with physical damage).
- Authoring app, cache, LODs, and export (package, scene, glTF).
- Thirteen archetypes: sedan, compact sedan, full-size sedan, hatchback, wagon, coupe, sports car, SUV, compact SUV, full-size SUV, pickup, van, box truck.
- Automotive geometry overhaul: surface design, design language (three families), wheel-arch profiles, aesthetic and batch-coherence validation.
- Test suite, visual regression, batch/fuzz/interior bots, and a benchmark.

## Next priorities

1. **Body detail fidelity** (visual quality)
   - Hood/front-face plateau ridge on some seeds.
   - Hood shut line breaking into dashes near the fender.
   - Lens bottom-edge artefacts on some headlight styles.
2. **Geometry follow-ups**: a recessed lower intake, a more truck-like compact SUV nose, rounded windshield and backlight corners.
3. **Performance**
   - The exterior stage takes about 50% of build time.
   - Options: precompute an end-corner lookup table for `project_end`, or run component generators on worker threads. Each generator fills its own `VGMeshBuilder`, so they are independent.
4. **Box-truck options**: cab-over cab, a box side door, flatbed and dump load modules (the chassis-cab split and dual rear wheels are done).
5. **Condition dents**: a low-frequency displacement on the body loft, drawn from the condition stream.

## Planned archetypes (architecture extensions)

| Archetype | What it needs |
|---|---|
| 3-row van / minibus | `seat_rows = 3` (sliding door and extra pillars already in place). |
| Bus | Architecture BUS: a flat front face (`face_bulge` → 0), a long greenhouse with repeated pillars from `extra_pillars`, multiple doors, and an interior seat grid. |
| Dual-rear-wheel pickup | `dual_rear` already exists (box truck uses it); a pickup needs wider rear fenders on the bed and dually hub caps. |
| Motorcycle | Needs a new body path (tube frame and tank/fairing shells). The shape model is car-specific, so this is a separate generator that shares definitions, RNG, materials, cache and export. |
| Convertible / targa | A roof-removal flag: no crown cells above `ROW_P3`, a top-frame trim, a tonneau cover. |

## Deferred / optional
- **CC0 texture sets** (fabric, leather, tire sidewall text) as optional material overrides. See CREDITS.md.
- **Baking wear masks** to textures for glTF export.
- **Openable doors, hood and trunk** as separate pivoted meshes. Door cut lines already exist.
- **In-editor inspector plugin** for live sliders. The runtime authoring app covers this today.
- **Vehicle physics and driving**: outside the core scope (spec 3).
