# SUNWAKE — First Light 0.2 status

Development checkpoint, December 12, 2026 (America/New_York).

## What changed

The ship now has a walkable interior derived from its actual module layout. Side neighbors create doorways; stacked rooms create floor hatches and ladders. The player can dock, walk to the airlock, board the greenhouse, restore it, recover a room, attach it upstairs, climb into it, return to the flight seat, and depart.

Habitats, cargo rooms, and greenhouses contain small sealed droplet tanks. They respond to the vessel's measured COM acceleration and rotation. The ship keeps moving when the player leaves the helm; its existing bounded flight assist can brake while the player watches the tank. G changes only tank gravity. Walking gravity remains a setting assumption.

The visual pass adds a cached original pixel planet texture, hull plates and rivets, station piping and lights, and furnished ship rooms. Runtime graphics remain an early procedural art pass; the README concept image is the longer-term visual target.

## Verification

Reference engine: **Godot 4.7.2.stable.official.ed1daf0bf**, Linux.

| Suite | Passing checks | Evidence |
|---|---:|---|
| Ship model | 60 | Construction, mass/COM/inertia, thrust and power, braking, coasting, saves |
| Station materials | 36 | Flowing material count, phase/heat accounting, finite tool storage, pressure, snapshots |
| Swept flight collision | 22 | Fast translation, initial overlap, near misses, tangency, separation |
| Ship interior | 48 | Generated doors/ladders, signed transforms, surviving-room state, tank dynamics, validated snapshots |
| Mission integration | 149 | Cabin/airlock transitions, restoration, construction, upstairs access, ship motion, inventory, schema migration and file persistence |
| Complete input replay | 33 | Flight, walking, jumping, climbing, tools, building, departure, and tank response through real synthetic keyboard/mouse events |
| **Total** | **348** | Automated checks; not a human control-feel rating |

The complete replay advances **1,721 fixed steps**. It contains no waypoint position assignments, direct material deletion, or direct mission-state edits. Pointer coordinates pass through the actual viewport/window transform. Eight checkpoints are available for native graphical capture.

The separate integration suite still directly positions actors for some isolated validation cases. It tests schema-2 saves of the cabin actor, generated interior, and tank state, plus ordinary JSON migration from schema 1. Invalid state is rejected before live-state mutation.

### Graphical capture pipeline

The local executor cannot create a graphical display. The repository now has a GitHub Actions runner using **Xvfb and Mesa software OpenGL** with the pinned official Godot release and its published checksum. It runs all suites and captures Godot's actual viewport after rendering. The initial baseline run succeeded and produced real flight, greenhouse, and shipyard screenshots.

The 0.2 graphical capture is pending this source commit's CI run. Each artifact records the source SHA, engine version, renderer, test logs, image dimensions and hashes, and complete replay assertions. Fixed capture timing is **not a real-time performance measurement**. A human control-feel playtest remains outstanding even after rendered screenshots are reviewed.

## Bugs found and fixed during this pass

- The station spawn was simultaneously near the console and the exit. The return-to-ship trigger now occupies a distinct left-hand zone, so F has a clear target.
- Godot decodes JSON numbers as floats, while Array membership compares types strictly. Explicit finite numeric version checks now accept valid schema 1/2 files and reject booleans, fractions, and non-finite versions.
- The builder returns to the view that opened it. Room removal relocates an invalid cabin actor to a safe surviving position.
- Forward room extensions retain the existing berth clearance; the earlier swept-translation and inventory protections remain covered.

## Current model boundaries

- Flight, the walking cabin, and the station use separate views of shared state. Custom ship rooms are real generated collision geometry; they are not a seamless common world renderer yet.
- The station has a 96 × 48 cellular material model and one pressure compartment. Physics callers use 60 steps/s; heavier station material updates use 20 steps/s. Pause/help stop gameplay simulation; dockside construction leaves station and tank simulation active.
- Station heat uses arbitrary HU, one HU per occupied cell per degree, and a 32-HU latent interval. It is not a calibrated continuum solver. The air source operates after all hull gaps are sealed; leak trails are presentation, not a pressure-velocity fluid solve.
- Onboard tanks hold 32 equal-mass droplets each, with inelastic contacts, local gravity, and translational/Coriolis/Euler/centrifugal frame terms. Speed and acceleration limits keep this experiment bounded. There is no incompressibility, surface tension, thermal behavior, material exchange, or feedback into ship mass/flight.
- Tank state persists in surviving installed rooms and in saves. Removing a room removes its contained experiment; refitting a room initializes its tank. General persistent cargo payloads are future work.
- Walking and tank coordinates use explicit transforms between module cells, ship space, and world space. The displayed interior grid has different horizontal and vertical scales; this is part of the prototype representation.
- Collision uses conservative swept module discs against static obstacles. Curved rotational paths, detailed impulses, structural stress, and ship fracture remain simplified or absent.
- Schema 2 preserves the same save filename for migration. Unreadable default saves still block automatic replacement until an explicit new journey. Reward/inventory totals are validated exactly.

## Next milestone

**Give the recovered greenhouse a useful water, power, and heat loop aboard the ship.**

Then add a second destination that needs a different physical solution and rewards a part that changes the next trip. Extend the bounded tank experiment toward moving material grids and ship/station transfer, with measured validation for each added interaction. Continue graphical playtesting and improve art, controls, readable effects, and audio around the complete journey.
