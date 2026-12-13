# SUNWAKE — prototype architecture and next decisions

## Scope and status

Godot 4 is the initial host for input, the game loop, rendering, and packaging. Its custom 2D drawing API supports the small procedural scenes used to test the first loop [1]. It does not supply SUNWAKE's complete material, pressure, construction, or restoration model.

The prototype uses separate flight, walkable ship-interior, and station views that share the same ship and mission state. A pure-data ship model supplies layout and handling. A station-local material model supplies water, ice, tool heat, and simplified compartment pressure. The game layer connects them through docking, restoration, inventory, building, and saving.

These are implementation boundaries and acceptance requirements. They do not certify a feature as complete. The README and test evidence must identify what the current commit actually demonstrates. The current ship interior includes a small bounded droplet tank experiment. This does not establish a general fluid solver for arbitrary moving ship interiors.

## Ownership of state

| Owner | Authoritative state | Responsibilities |
|---|---|---|
| Ship model | Modules, vessel position and velocity, angle and angular velocity, assistance mode | Validate layout; calculate mass properties; advance flight |
| Material world | Material cells, cell temperatures, compartment pressure, power, tool reservoir | Move material, exchange heat, change phase, apply valid tool actions |
| Ship interior | Rooms derived from authoritative modules, walking tiles/doors/ladders, contained droplet tanks | Keep geometry aligned with construction; advance bounded onboard experiments; validate snapshots against ship layout |
| Mission/game layer | View and interaction state, destination state, recovered inventory, objective progress | Coordinate docking, boarding, recovery, building, and saving |
| Renderer/UI | Camera and transient presentation | Draw model state and explain available actions |

Rendering must not become the authority for collision, recovery rewards, or placement validity. Input requests an action; the owning model checks it and returns a result. Failed actions return a useful reason and leave the state unchanged.

## Time and simulation

Advance gameplay through a fixed physics step. Pass the step duration into the models; never tie fluid movement or heat delivery to rendering frequency. Expensive material updates may use a documented integer subdivision, such as one update every several physics ticks, while accounting for the corresponding elapsed time.

Keep each integration step bounded. If a future real-time loop accumulates a backlog, distinguish processing it, deliberately slowing the simulation, and dropping time. Do not silently discard elapsed simulation time and describe the resulting frame rate as real-time performance. Pause menus and build mode should have an explicit pause policy.

Use deterministic initial conditions and a stable update order for model tests. Repeatability on the tested build is a useful starting gate. It is not a claim of bit-identical simulation across operating systems, CPU architectures, or future engine versions.

Report performance alongside scene size, active material cells, body/module count, step rate, and measured machine. Startup, loading, and steady play have different costs. No performance target is proven by a small headless test alone.

## Ship layout and flight

Represent modules by kind, integer grid cell, and orientation. Keep module definitions separate from instances. Definitions hold mass, footprint, power behavior, and propulsion metadata. Instances eventually hold damage, inventory, temperature, and device state.

Validate a construction transaction before applying it: known module type, valid bounds, empty footprint, available inventory, and connection to the vessel. For removal, validate the remaining graph and required systems first. Transfer recovered parts and decrement inventory in the same accepted transaction; do not award or spend them twice if an interaction repeats.

Compute total mass and center of mass from the layout. Compute rotational inertia from module size and distance from that center. When properties change, keep the intended world reference point stable; changing the center of mass must not cause an unexplained visible teleport.

Advance linear and angular velocity using bounded thrust and torque. Assistance uses the same force budget as ordinary maneuvering. Available power limits sustained propulsion. Initial flight can use aggregate engine forces; a later controller should allocate individual thrusters while respecting their positions, directions, saturation, and damaged state.

Docking is a guarded state transition using proximity, relative velocity, and alignment. Once secured, apply a defined constraint rather than allowing simultaneous free flight and construction. The starter's separate boarding view is a presentation choice, not a seamless moving-interior implementation.

## Material world

The first station model uses a 96 × 48 cell grid. Compact arrays hold material IDs and temperatures. A small catalog defines whether a cell blocks passage, moves as liquid, or can change phase. Track gameplay heat units consistently; do not label them joules unless capacities and exchange rules justify that unit.

Water movement must conserve material count when there is no source, sink, or declared phase change. Alternate or otherwise control update order to limit directional scan bias. Moving a material also moves the state associated with that material. A single cell must not advance repeatedly during one update because of an in-place scan.

Thermal exchange should preserve the chosen accounting model. Tool heating draws from a bounded reservoir; cooling returns heat only up to capacity. If phase change uses simple thresholds instead of latent heat, document that approximation. Do not claim physical energy conservation from a temperature clamp.

The initial pressure model represents one compartment. A breach permits finite outflow; an operating air source can replenish the room. Pressure stays bounded and approaches the state implied by sources and openings. Visible particles can communicate the flow, but their paths do not prove that a fluid-pressure solver exists.

Later compartment topology can use connected air regions and an opening graph. Rebuild only affected regions when walls or doors change. Distinguish external vacuum, sealed empty spaces, and open connections. Avoid perpetual suction after pressures equalize and avoid treating vacuum as an instant freezing rule.

## Moving interiors: current experiment and remaining risk

Current rooms use a 12 × 10 local cell block per module. The same authoritative layout generates side doors and vertical ladder hatches. Explicit helpers convert interior cells to ship coordinates and world space; negative module coordinates use floor division.

Onboard tanks currently hold 32 equal-mass droplets each. Raw world-space COM acceleration, angular velocity, and angular acceleration feed local translational, Coriolis, Euler, and centrifugal terms. Inelastic particle and wall contacts, speed limits, and acceleration limits keep this small experiment bounded. It has no surface tension, incompressibility, thermal behavior, or feedback into ship mass/flight. Walking uses fixed cabin gravity; the G control changes only the tank experiment. Surviving room tanks persist through construction, and snapshots validate the interior against the ship module list.

The next general model should give each vessel or station its own local material grid and rigid transform. Local coordinates preserve cell adjacency when a vessel rotates. Transform points, directions, and interactions between local and world space through explicit helpers. Avoid re-rasterizing an entire ship into a world grid every frame.

This solves a representation problem, not all of the dynamics. A moving grid needs consistent treatment of acceleration, rotation, and material momentum. Liquids and loose bodies must respond to the chosen frame model. Cross-vessel transfer through docks needs clear ownership and conservative handoff. Collision between two independently transformed grids also requires its own method.

A cabin gravity device is explicit setting fiction and can simplify early interior rules. It does not excuse unexplained downward flow in an unpowered, weightless room. Prototype these cases separately before promising seamless material simulation during arbitrary flight. Structural fragmentation adds another ownership problem: detached cells must become a new body with consistent mass and momentum.

## Persistence

Use a versioned save envelope. Schema 2 stores the generated interior state, cabin actor position, and resume view. Schema 1 remains loadable and derives its missing interior from the saved ship. Godot JSON numbers decode as floats: validate version numbers with explicit finite numeric equality, not type-sensitive Array membership. Store module kind, cell, orientation, flight state as needed, recovered inventory, destination completion, and enough material state to honor the documented save behavior. Avoid saving engine node identities or transient rendering objects.

Parse into temporary data, then validate types, finite numeric values, limits, known catalog entries, connectivity, resource counts, and mission consistency. Apply only a valid complete snapshot. Preserve an unreadable save for diagnosis and show a useful message; never silently overwrite it with a new game.

Prefer a temporary file followed by an atomic replacement where supported. Define migration steps as the schema changes. A completed objective and its reward must round-trip together so reload cannot duplicate a module or erase it. Document any scene reset on reload as a temporary limitation.

## Validation and expansion gates

Model tests should exercise meaningful invariants: connected construction, rejected destructive removals, expected mass/center/inertia changes, slower acceleration under equal thrust with added mass, unassisted coasting, bounded assisted braking, material count, thermal budget, pressure convergence, repeatable replay, and invalid-save rejection without partial mutation.

An integration check must traverse the actual mission state changes: approach, dock, restore, recover once, attach, depart, and reload. Headless execution is supported by Godot's command-line workflow [2], but it does not assess visual quality or control feel. Record human or graphical checks separately and state when they were unavailable.

Prioritize the next work in this order:

1. Complete and verify the end-to-end first mission.
2. Improve flight controls, docking feedback, and construction clarity.
3. Make one recovered ship device useful through a real resource loop.
4. Extend the bounded moving-frame tank experiment toward material grids and compartment connections.
5. Add a second destination with a different material problem.
6. Expand structural damage, salvage ownership graphs, large liquid volumes, art, sound, and performance work as measured needs require.

Do not describe a future system as implemented merely because its data fields or interface exist. Each milestone needs a visible result, an executable check where appropriate, and an honest account of its remaining approximations.

## References

1. [Godot — Custom drawing in 2D](https://docs.godotengine.org/en/stable/tutorials/2d/custom_drawing_in_2d.html).
2. [Godot — Command line tutorial](https://docs.godotengine.org/en/stable/tutorials/editor/command_line_tutorial.html).
3. [Noita — official material-simulation FAQ](https://noitagame.com/).
4. [Petri Purho — Exploring the Tech and Design of Noita](https://www.gdcvault.com/play/1025695/Exploring-the-Tech-and-Design).
