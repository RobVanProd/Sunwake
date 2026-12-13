# SUNWAKE — playtest evidence

This record separates automated gameplay checks from inspection of rendered frames and human control testing. A passing headless route does not establish visual quality, graphical frame rate, or how the controls feel to a person.

## Current 0.2 automated evidence

The walkable-ship development build passed **149/149 main-scene integration checks** and **33/33 continuous replay checks** on Godot 4.7.2, Linux, headless.

The integration suite retains the original construction, material, docking, collision, recovery, inventory, and persistence regressions. It now also covers ship-to-station transitions, walking through generated rooms, climbing into a newly installed greenhouse, tank-gravity controls, continued ship motion inside the cabin, moving-frame tank response, full version-two interior saves, and migration of a version-one JSON journey. Its targeted station checks still directly position the astronaut where stated in the suite.

The separate `scripts/capture_suite.gd` replay removes those position shortcuts. It uses synthetic keyboard and pointer events through `Input.parse_input_event`, then advances the real main scene at 1/60-second steps. Pointer coordinates pass through the viewport's screen transform, so the same logical aim works with the small headless window and with scaled graphical windows. The harness does not assign ship or astronaut waypoint positions, replace material cells, set restoration flags, or grant rewards directly.

The passing replay completed **1,721 physics steps** through this route:

1. Fly from the starting position with thrust and bounded braking; press F to dock.
2. Walk from the cockpit to the ship airlock and board the station.
3. Power the station, walk to the obstruction, and use pointer-driven heating to open it.
4. Jump over the warm machine, reach and patch the breach, and wait for operating pressure.
5. Recover the greenhouse, cross the obstacle again, and walk back through the airlock.
6. Open the shipyard and install the greenhouse at module cell `(1, -1)` using the pointer.
7. Walk to its generated ladder, climb upstairs, and step onto the greenhouse floor.
8. Descend, walk back to the cockpit, depart, and fly the changed ship.
9. Enter the cabin while moving; confirm that bounded braking reaches the onboard tank experiment and preserves droplet count.

These explicit simulation steps are not a wall-clock frame-rate result. The replay's manifest records assertions, stages, viewport/window sizing, input method, and any capture files. A headless replay records no PNG captures. A graphical run writes images directly from the Godot viewport at the same checkpoints.

### Fix found by the expanded tests

The first version-two loader used array membership to accept schema versions 1 and 2. Godot's JSON parser returns numbers as floats; the observed membership check rejected a valid JSON version even though numeric equality succeeded. The loader now validates numeric type, finiteness, and explicit allowed values. The suite verifies valid version-one JSON migration, version-two JSON/file loads, and atomic rejection of boolean, fractional, and infinite schema values.

## Baseline station traversal

**Build scope:** the First Light 0.1 station, before the walkable custom-ship extension.

**Environment:** Godot 4.7.2, Linux, headless. The actual main scene ran with `--test`, which disables automatic use of the player's journey save. Its automatic processing was disabled so a probe could advance `_physics_process` in explicit 1/60-second steps.

The probe positioned the ship at the docking origin to isolate the station route. After docking, it did **not** reposition the astronaut. Movement and jump inputs used `Input.parse_input_event`; heating and patching used the main scene's real range-checked tool API. No ice cells, pressure values, or objective flags were replaced to force completion.

| Step | Observed result |
|---|---|
| Settle at the station spawn, press F | Power switched on; astronaut feet settled at `(18.0, 39.875)` |
| Walk toward the ice | Reached approximately `x = 38.90` |
| Heat cells `x = 42..44`, `y = 36..39`, twelve steps per target | Actual phase changes opened the walking passage; the reservoir fell from 1,800 to 600 HU |
| Walk to `x = 63`, then hold right and jump for 45 steps | Cleared the warm machine and landed near `x = 77.22` |
| Walk to `x = 83`, patch `(89, 25)` for twenty steps | The tool reached and repaired the breach |
| Advance another 420 steps | Restoration became true; pressure reached approximately `0.9967` |
| Press F near the seed bank | Recovery succeeded |
| Walk to `x = 73`, then hold left and jump for 45 steps | Cleared the machine on the return trip and landed near `x = 60.12` |
| Walk to the left airlock and press F | Reached `x = 12.30` and returned to flight in the baseline build |

This verifies that the existing station's frozen passage, machine obstacle, tool reach, seed bank, and return route can be traversed through the actual controller. It does not cover the later ship-interior transitions, an uninterrupted flight approach, or pointer-driven tool aiming.

## Baseline interaction finding

The original station spawn `(18, 36)` lies inside both the power console's eight-cell interaction radius and the `x < 19` airlock region. A direct API probe confirmed that pressing F there toggles power while leaving the ship docked, because the console check runs first.

The return trip succeeds farther left, as the traversal above establishes. The overlap nevertheless made an airlock prompt ambiguous. The 0.2 extension gives the station return trigger priority at `x < 15`, then checks the console. The continuous replay passes through that return transition.

## Graphical evidence

No rendered-frame or human-control conclusions are recorded in this section yet. Add capture filenames, the exact scenario, observations, and any resulting fixes only after the frames have been generated and inspected. Keep concept art separate from executable captures.

## Remaining gameplay checks

Inspect the rendered replay frames for clipping, legibility, material contrast, and useful framing. Human control testing still needs to assess flight feel, whether prompts teach the route, and whether restoration is satisfying. The onboard tank is a bounded droplet experiment; its passing motion and count checks do not establish a general liquid-pressure solver, a complete powered life-support system, or full material simulation inside moving ships.
