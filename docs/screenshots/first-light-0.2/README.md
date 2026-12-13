# First Light 0.2 — actual gameplay captures

These eight images come directly from Godot's rendered viewport during the complete input-driven mission. They are unedited 960 × 540 PNG files.

- Tested source: [`da75124`](https://github.com/RobVanProd/Sunwake/commit/da75124727152547e4b03258af95934ee33a525c).
- [Successful native CI run](https://github.com/RobVanProd/Sunwake/actions/runs/49062448433).
- Engine: Godot 4.7.2, Linux, Xvfb and Mesa llvmpipe.
- Functional validation: **363 checks**. Native replay: **56/56**, comprising the same 48 gameplay/pointer checks plus 8 screenshot-save checks.
- Replay: **1,721 fixed simulation steps** through keyboard and mouse input; no waypoint teleports or direct restoration/reward edits.
- Native rendering logs: **0 engine errors**. Software-driver V-Sync warnings do not establish or affect a performance result.
- [Provenance and image hashes](../../validation/first-light-0.2/index.json), [full replay manifest](../../validation/first-light-0.2/journey_manifest.json), and [test output](../../validation/first-light-0.2/test_results.txt).

This is a checkpoint gallery from an automated playtest. It is not a continuous video, a frame-rate benchmark, or a human control-feel assessment. The separate [concept art](../../art/sunwake_concept.png) describes the longer-term art direction.

## Departure

The starter ship begins the trip to Hearth Nine.

![Departure](flight_start.png)

## Docked cabin

The pilot has docked and can walk from the seat to the labeled airlock.

![Docked cabin](ship_initial.png)

## Before restoration

The station has lost its air. A persistent breach marker remains visible; the frozen passage blocks the route.

![Before restoration](station_before.png)

## After restoration

Power is on, the lower ice passage is open, the hull is sealed, pressure has recovered, and the seed bank has been collected.

![After restoration](station_restored.png)

## Custom construction

The recovered greenhouse is fitted above the living quarters. Mass rises from 18 to 22.5; thrust-to-mass falls from 100 to 80.

![Custom construction](shipyard.png)

## Inside the room you built

The astronaut climbed the generated ladder and is standing in the fitted greenhouse.

![Inside the room you built](ship_interior.png)

## Flying the changed ship

The same upper room is visible on the departing vessel. The first mission is complete.

![Flying the changed ship](flight_upgraded.png)

## Aboard while moving

The ship continues moving and its bounded braking changes the distribution of droplets inside both tanks.

![Aboard while moving](ship_inertia.png)
