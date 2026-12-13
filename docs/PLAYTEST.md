# SUNWAKE — playtest evidence

This record separates automated gameplay checks from inspection of rendered frames and human control testing. A passing headless route does not establish visual quality, graphical frame rate, or how the controls feel to a person.

## Current 0.2 automated evidence

The walkable-ship development build passed **149/149 main-scene integration checks** and **48/48 continuous replay checks** on Godot 4.7.2, Linux, headless.

The integration suite retains the original construction, material, docking, collision, recovery, inventory, and persistence regressions. It now also covers ship-to-station transitions, walking through generated rooms, climbing into a newly installed greenhouse, tank-gravity controls, continued ship motion inside the cabin, moving-frame tank response, full version-two interior saves, and migration of a version-one JSON journey. Its targeted station checks still directly position the astronaut where stated in the suite.

The separate `scripts/capture_suite.gd` replay removes those position shortcuts. It uses synthetic keyboard and pointer events through `Input.parse_input_event`, then advances the real main scene at 1/60-second steps. Pointer events use the viewport's final transform to map logical positions to window coordinates. Native runs also call `Viewport.warp_mouse` because the game polls the actual desktop cursor. Fifteen checks compare requested and observed logical targets before tools or building act. The harness does not assign ship or astronaut waypoint positions, replace material cells, set restoration flags, or grant rewards directly.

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

The first native 0.2 replay also failed its ice-passage assertion even though the headless route passed. Investigation found that injected mouse events did not move the operating-system cursor used by the native viewport. The correction synchronizes the cursor, injects window-relative events, and records requested/observed coordinates. This follows the distinction documented in [Godot's Input API](https://docs.godotengine.org/en/stable/classes/class_input.html#class-input-method-parse-input-event) and implemented by `Viewport::get_mouse_position` in the engine. The mission assertion remains unchanged.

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

The final native run on source [`da75124`](https://github.com/RobVanProd/Sunwake/commit/da75124727152547e4b03258af95934ee33a525c) passed: [CI run 49062448433](https://github.com/RobVanProd/Sunwake/actions/runs/49062448433). It used Godot 4.7.2 with an X11 virtual display and Mesa llvmpipe. The native replay passed 56/56 checks across 1,721 steps: 48 gameplay/pointer checks repeated natively and eight successful image writes. All 15 observed pointer targets stayed within one logical pixel of the requested position. All native capture logs were free of engine errors.

| Captured state | Observed result |
|---|---|
| `flight_start.png` | Starter ship, route marker, speed/mass/power display, and flight controls visible |
| `ship_initial.png` | Connected rooms, astronaut at cockpit, persistent airlock label, and boarding instructions |
| `station_before.png` | Frozen obstruction and depleted pressure; the repair marker remains visible at zero pressure |
| `station_restored.png` | Lower walking passage open, breach sealed, pressure at 100%, lights on, and recovery displayed |
| `shipyard.png` | Greenhouse fitted at `(1, -1)`; mass 22.5 and thrust/mass 80 shown |
| `ship_interior.png` | Astronaut inside the fitted upper room, continuous ladder, current-room name, and clear action area |
| `flight_upgraded.png` | The upper greenhouse appears on the departing ship; mission completion and speed are visible |
| `ship_inertia.png` | Ship remains under way; droplets have shifted in both bounded tanks |

The PNG files, exact source revision, capture manifests, image hashes, renderer information, and test output are preserved in the [gameplay gallery](screenshots/first-light-0.2/README.md) and [validation record](validation/first-light-0.2/index.json). The images are unedited game-viewport captures, separate from concept art.

Screenshot review also drove concrete fixes: the persistent breach marker, airlock label, status-panel contrast, distinct builder abbreviations, room-label placement, and cabin framing. The restored state exposed an invalid lamp polygon that ordinary headless execution could not catch. Correcting its vertex coordinates removed the rendering errors; the capture gate now rejects `ERROR:` and `SCRIPT ERROR:` log lines even if the process exits successfully. Expected V-Sync warnings from software OpenGL are counted separately.

## Remaining gameplay checks

The rendered frames have been inspected for clipping, legibility, material contrast, and framing. Human control testing still needs to assess flight feel, whether prompts teach the route, and whether restoration is satisfying. Art remains a simple procedural pass. The onboard tank is a bounded droplet experiment; its passing motion and count checks do not establish a general liquid-pressure solver, a complete powered life-support system, or full material simulation inside moving ships.
