# SUNWAKE — First Light status

Initial repository build, December 12, 2026 (America/New_York).

## What exists

A native Godot starter game connects a complete small mission: pilot a modular ship, approach a greenhouse station, dock, operate tools on a material grid, restore the compartment, recover one greenhouse module, attach it to the ship, and depart. The custom ship and destination state persist through save/load.

The game is an early prototype. Its runtime graphics are simple procedural shapes and material pixels. The large image in the README is the intended art direction, not a screenshot of this build.

## Verified results

Reference engine: **Godot 4.7.2.stable.official.ed1daf0bf**, Linux, standard build.

| Check | Result | What it establishes |
|---|---:|---|
| Ship model | 60 checks passed | Connected construction, rejected splits, mass/COM/inertia, bounded braking, coasting, engine torque, power limits, validated saves |
| Material model | 36 checks passed | Moving material count, latent heat, modeled heat accounting, finite tool store, pressure convergence, restricted repair, repeatable state and snapshot continuation |
| Flight collision | 22 checks passed | Swept rock/station contact, high-speed translation, near misses, tangency, starting overlap, moving away from contact |
| Main-scene mission | 99 checks passed | Input-driven thrust, docking guards, real restoration tools, collider passage, one-time recovery, inventory transactions, extended-ship docking, departure, mission completion, file/JSON persistence, invalid-save protection |
| **Total** | **217 checks passed** | Automated assertions on this engine/build |

The project imports through the headless editor. A headless main-scene smoke run also starts and advances without script errors. Commands are in the README.

The integration suite instantiates the actual scene and sends synthetic flight input. It directly positions the astronaut near individual interactions, then uses the real heat, patch, recovery, construction, and persistence APIs. It tests movement across the thawed ground-level opening. This is useful functional evidence; it is not a complete human traversal or a visual playtest.

Graphical capture/manual control testing was unavailable in the build environment: there is no usable graphical display, and local display-server socket creation is restricted. No visual quality, graphical frame-time, or full-performance result is claimed. The repeated-state checks establish repeatability on this tested build, not cross-platform bitwise determinism.

## Current behavior and approximations

- The 960 × 540 logical viewport draws a flight scene, a boarded station scene, and a dockside ship builder. Boarding changes views.
- The ship layout controls its cutaway appearance, mass, center of mass, inertia, engine torque, and power-limited thrust. The berth adjusts for forward room extensions so the hull remains outside the station.
- Collision sweeps each module as a conservative disc against static rocks and an expanded station rectangle. Fast translation is checked. Curved rotational sweeps, precise hull contacts, structural damage, and collision energy accounting remain simplified or absent.
- Station materials use 96 × 48 cells. Physics callers run at 60 steps/s; heavier material updates run at 20 steps/s. Pause/help stop gameplay simulation. The station continues to evolve during dockside construction.
- Each occupied cell uses one arbitrary heat unit per degree, plus a 32-HU latent-heat interval for water/ice. Heat is an explicit game accounting model, not a calibrated real-world thermodynamic solver.
- Pressure is one compartment value. Outflow declines with pressure. The regulated air source operates after all hull breaches are sealed. Rendered leak trails communicate that state; there is no pressure-velocity fluid solver or force on the astronaut.
- Downward station gravity is an explicit setting assumption. Free-floating liquids and materials in moving ship interiors are not implemented.
- Patching adds material from an abstract suit supply; cutting removes material and its heat from the local model. These are explicit source/sink actions, not closed-system conservation claims.
- The greenhouse reward can exist exactly once, either installed or in inventory. All current module pools are validated on save load. Invalid snapshots do not partially mutate live state.
- Saves use a versioned JSON envelope, validated model snapshots, temporary replacement, and a previous-save backup. Material snapshots preserve exact scalar budgets in a compact byte representation to avoid JSON float rounding changing resumed model state.
- An unreadable default save blocks further default-path writes until the player explicitly starts a new journey. Alternate save paths remain available to tests. `N` only works while paused.

## Known limitations

There is one destination and one objective. The recovered greenhouse changes the ship's shape, mass, and power demand; it does not yet grow plants or replenish supplies. Cargo capacity, crew, and radiator thermal roles remain catalog metadata. No NPCs, audio, combat, injury, ship fracture, star-system travel, arbitrary salvage, seamless walking ship interiors, or moving interior fluid simulation are implemented.

The shipyard has a fixed-size grid and a small catalog. It supports adjacent placement and safe removal; it has no module rotation controls, shape editing, or cosmetic palette editor. Flight has a static station and simplified units. Assist tuning, camera behavior, tool feedback, legibility, and overall feel need graphical playtesting.

## Next playable milestone

**Walk through the ship you built, then fly it with a small material experiment aboard.**

1. Run a desktop playtest of First Light. Capture actual gameplay and fix control/visual problems found there.
2. Generate connected, traversable ship rooms from the existing module layout. Keep the cutaway, collision, doors, and saved layout in agreement.
3. Add a small vessel-local material grid with explicit coordinate transforms. Validate a water container under translation, rotation, braking, docking, and a gravity change before expanding its size.
4. Make one recovered device useful aboard the ship: for example, a greenhouse water loop with a real power/heat cost.
5. Add a second destination with a different restoration problem and a useful part that changes the next trip.

Keep the complete flight → restore → build → depart loop runnable while extending it. Performance work should respond to measured costs in that loop.
