# SUNWAKE

**Fly a home you build yourself. Bring forgotten places back to life.**

SUNWAKE is a space exploration and restoration game built around reactive pixel materials, direct piloting, and a ship that grows from the parts you recover. Warm cabins, worn machinery, strange gardens, and quiet space define its intended mood.

![SUNWAKE 0.2: standing inside the recovered greenhouse fitted above the ship's living quarters](docs/screenshots/first-light-0.2/ship_interior.png)

*Actual Godot viewport capture from the complete input-driven mission. [See all eight gameplay checkpoints and their provenance](docs/screenshots/first-light-0.2/README.md).*

## Current build: First Light, prototype 0.2

This repository includes a runnable **native Godot prototype** and the longer-term game design. The first mission connects flight, restoration, and ship building:

1. Pilot your ship to **Hearth Nine**.
2. Brake and align with its docking beacon. Walk through your ship to the airlock, then board the greenhouse.
3. Restore power, thaw a walkable passage through the ice, and patch the hull breach.
4. Recover the living seed bank and its greenhouse module.
5. Fit that module to your own ship in the dockside builder, then walk into the room you added.
6. Depart in the altered vessel. Save and reload the journey.

### Implemented

- Direct 2D flight with thrust, reverse jets, strafing, rotation, optional flight assist, and force-limited braking.
- A connected modular ship layout with mass, center of mass, rotational inertia, off-center engine torque, and propulsion limited by reactor power.
- A dockside builder with finite spare parts, placement preview, connectivity checks, removal/refunds, and the recovered greenhouse.
- Walkable ship rooms generated from that same layout, with side doors, floor hatches, and ladders to vertically attached rooms.
- Small onboard droplet tanks that react to actual ship acceleration, braking, and rotation, plus an experimental tank-gravity toggle.
- A 96 × 48 material grid with moving water, ice, metal, glass, heat conduction, latent heat, and a finite heat-tool reservoir.
- A simplified compartment pressure model: finite outflow through hull gaps and a regulated air supply after repair.
- A small astronaut controller, reachable tools, actual collision with the frozen obstruction, mission interactions, and one-time recovery.
- Versioned saves for the ship, material state, mission, and module inventory. Invalid loads leave live state untouched; an unreadable main save blocks automatic replacement until an explicit new journey.
- Automated model and mission tests, a complete input-driven replay, and native viewport capture CI. See [current validation and limits](docs/STATUS.md).

### Boundaries of this prototype

Flight, the walking ship interior, and the boarded station use separate views of shared state. The station has a material grid; onboard tanks use a bounded droplet model, not a full moving-grid fluid solver. The starter uses one static destination and simplified collision and pressure rules. It does not yet include combat, ship fracture, NPCs, a star-system campaign, audio, final pixel art, arbitrary salvage, or material transfer between ship and station.

Cargo, habitat, radiator, and greenhouse modules affect mass and power now. Their future storage, crew, heat-rejection, and biological systems are described in the design; metadata alone does not implement those systems.

## Run

Reference engine: **Godot 4.7.2**, standard build. No plugins, external packages, or asset downloads are needed. Compatibility with other engine versions has not been verified.

Open `project.godot` in Godot and press **F5**, or run from this directory:

```bash
godot --path .
```

For a first command-line checkout, import the project once:

```bash
godot --headless --path . --editor --import --quit
```

Use `godot4` instead if that is the executable name on your machine. The game currently targets keyboard and mouse on desktop.

## Controls

| Context | Controls |
|---|---|
| Flight | **W/S** forward/reverse thrust; **A/D** rotate; **Q/E** strafe; hold **Space** to brake |
| Flight assist / cabin | **X** toggles assistance; disabling it permits unassisted coasting. **Tab** leaves the helm for the cabin while the ship keeps moving |
| Aboard your ship | **A/D** walk; **W/S** climb ladders; **Space** jump; **F** at the seat pilots/undocks; **F** at the airlock boards a docked station; **G** toggles tank gravity only |
| Dock | **F** near the amber beacon, facing right, below 35 world units/s and low spin |
| Greenhouse | **A/D** walk; **Space** jump; **F** operates the nearby console, recovers seeds, or returns aboard through the left airlock |
| Tools | **1** heat; **2** cool; **3** patch; **4** cut; aim with mouse and hold **left mouse** within 18 cells |
| Shipyard | **B** while docked; **1–5** select modules; **left mouse** installs; **right mouse** returns a module; **B/Escape** closes |
| Journey | **F5** save; **F9** load; mission/build actions also save |
| Help/pause | **H** help; **Escape** pause/resume; **N** while paused starts a new journey |

The heat tool starts with 1,800 of 3,000 game heat units. Cool material to refill it; heat material to spend that store. Aim at the **bottom of the ice barrier** to make a four-cell-high walking passage. The warm machine beyond the barrier is another finite source. Patch repairs original hull/panel locations. Cut removes metal or glass; use heat on ice.

The station's air pump waits for a sealed hull. With power restored, no breaches, a ground-level passage, and pressure at least 75%, the seed bank can be recovered. Press **B**, choose the greenhouse, attach it beside a room, then return to the left airlock and press **F**. You can walk into an attached upper room by climbing its ladder. Return to the flight seat and press **F** to undock.

## Validation

Run the focused suites from the repository root:

```bash
godot --headless --path . --script tests/test_ship_model.gd
godot --headless --path . --script tests/test_material_world.gd
godot --headless --path . --script tests/test_flight_collision.gd
godot --headless --path . --script tests/test_ship_interior.gd
godot --headless --path . --script tests/test_mission.gd -- --test
godot --headless --path . --script scripts/capture_suite.gd -- --test --replay-only
godot --headless --path . --quit-after 120 -- --test
```

The mission suite checks state transitions and persistence, using direct positioning for some isolated cases. A separate complete replay flies, walks, jumps, climbs, operates tools, and places the greenhouse through synthetic keyboard and mouse input, without waypoint teleports or direct mission-state edits. These are automated playtests, not a human control-feel assessment. [CI](.github/workflows/validate.yml) runs the tests and records actual Godot viewport screenshots using a virtual display. Recorded results and known limits belong in [STATUS.md](docs/STATUS.md).

## Design and development

- [Game design](docs/GAME_DESIGN.md): player fantasy, piloting, ship building, material interactions, art direction, and the complete first mission.
- [Architecture](docs/ARCHITECTURE.md): model ownership, fixed steps, construction, thermal/pressure approximations, persistence, and moving-interior risks.
- [Current status and next milestone](docs/STATUS.md): what has actually been tested and what to improve next.
- [Rendered gameplay gallery](docs/screenshots/first-light-0.2/README.md): the first mission, restored station, fitted greenhouse, and departure.
- [Concept art](docs/art/sunwake_concept.png): the longer-term art direction, separate from current executable screenshots.
- [Contributor/agent instructions](AGENTS.md): preserve the integrated playable loop and separate results from intentions.

The next major goal is to **make the recovered greenhouse useful aboard the ship**, with an actual water/power/heat loop, then add a second destination with a different physical problem. The bounded tank experiment is an early check of moving-frame behavior; general material grids, ship/station transfer, and pressure compartments still need work. Improve the art, flight feel, and material readability through playtesting along the way.
