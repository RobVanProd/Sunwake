# SUNWAKE — game design

> Fly a home you build yourself. Bring forgotten places back to life.

## Status and authority

**Approved by Rob:** the name SUNWAKE; a space setting; Noita-inspired pixel visuals and material simulation with a different game identity; piloted space flight; and ship customization that lets the player build a unique vessel over the journey.

**Proposed design:** the restoration adventure, heat-transfer tool, setting details, progression, controls, and mission structure below. These give the approved direction a concrete first test. They can change when play reveals a better answer.

**First prototype scope:** one local flight area, one greenhouse destination, a small module catalog, a material simulation demonstration, and the complete departure-to-return loop. This document describes intent, not proof that each feature works. See the README and recorded validation results for the build's actual status.

## The player fantasy

You travel an old space route aboard a small service ship. Its paint has worn thin, its rooms came from different manufacturers, and its radio sometimes finds someone who needs help. Some destinations still have residents. Others have kept running long after their owners left.

Your work restores places and changes your home. A repaired outpost becomes a useful stop. A recovered greenhouse adds a room with living things. An extra engine changes how the ship handles. A carefully chosen radiator makes a demanding piece of equipment practical.

The player should feel capable because they understand the world. Water follows a route they opened. A hatch moves because they thawed its mechanism. A ship stops where they intended because they judged its momentum. Difficult situations allow more than one useful response.

Noita's stated material rules and its developer's discussion of falling-sand simulation and destructible rigid bodies are references for reactive environments [1][2]. SUNWAKE's identity comes from flight, restoration, a persistent home, and the consequences of changing physical systems.

## Three design commitments

1. **The ship is home and equipment.** Its shape, rooms, machinery, and cargo should matter to both daily use and flight.
2. **Materials create choices.** Heat, water, ice, pressure, power, and loose objects must help players do things. Add a material because it creates an interesting interaction.
3. **Restoration leaves evidence.** A place grows brighter, sounds different, and becomes useful when its systems return. Persistent changes should be visible before they become menu rewards.

The intended mood combines curiosity, practical skill, occasional danger, and the comfort of a familiar cabin. Combat can serve a later destination; it is not necessary to prove this core.

## The main loop

Choose a destination and prepare the ship. Fly there under direct control, reading distance, relative speed, and hazards. Match the dock's approach and secure the ship. Board the destination, inspect its condition, and choose how to restore what matters. Recover useful parts or living material, return aboard, fit a worthwhile change, and depart in the altered ship.

An early trip should take roughly ten to twenty minutes as a design target. Travel within the local area must include piloting decisions. Future route selection can connect distant areas without requiring long stretches of empty flying.

Persistent progress includes restored sites, contacts, recovered module inventory, ship layout, and visible damage or repairs once those systems exist. Recovery from failure should preserve the player's investment in their home; the exact cost needs playtesting.

## Space flight

Use a fixed-orientation side view with a camera that gives room to see the approach. The ship can translate and rotate in the local flight area. Thrust changes velocity; releasing thrust does not automatically erase momentum.

The first flight model should make mass, thrust, available power, and rotational inertia matter. The player can use assistance for braking and turn control. Assistance must use bounded forces, so a heavy ship still takes longer to stop and a weak power system still limits its engines. An unassisted option exposes coasting directly.

Docking rewards a controlled approach. Range, relative speed, and orientation should be visible and generous enough to learn. A clear indicator explains why docking is unavailable. Avoid a precision challenge whose only feedback is a rejected button press.

Later hazards can include drifting wreckage, confined approaches, and unstable cargo. Collision damage, accurate individual thruster allocation, moving docks, and navigation around large rotating structures are separate milestones. The first build should establish enjoyable handling before adding their costs.

## Building a unique ship

Start with connected modules on a small grid: cockpit, power source, propulsion, and habitation. Recovery adds a limited inventory of cargo rooms, engines, radiators, and a greenhouse. The initial builder operates while docked, where it can explain placement without a time limit.

Every placement should answer three questions: does it connect, what does it add, and what does it cost? Show the ghost module, connection result, mass change, and relevant power or thrust effect before placement. Removing a room must preserve a connected vessel and essential systems. Canceling a placement must leave inventory unchanged.

Module placement changes the silhouette immediately. The longer-term aim is a matching interior: a room exists in the layout because it exists aboard the ship. Crew routes, doors, pressure boundaries, storage, and work areas then give arrangement a purpose beyond statistics.

Mass and center of mass change handling. Engine placement can create torque. Equipment draws power and eventually produces heat that must go somewhere. Those relationships should remain visible and understandable; a hidden optimizer should not erase every consequence of the player's design.

Cosmetic choices can add paint, lamps, furniture, and small keepsakes after the basic construction loop works. Salvage should offer a memorable choice between useful parts, rather than an unlimited catalog immediately. EVA construction and recovery of arbitrary room sections belong to a later stage with explicit ownership, connection, and resource rules.

## Materials and the heat tool

Begin with metal, glass, water, and ice. The heat tool transfers a limited quantity of heat into or out of reachable material. Its reservoir gives the player a clear budget. Warming a frozen passage can release water; cooling a spill can create a temporary barrier. Tool effects should agree with their visible range and resource use.

Pressure adds a separate set of decisions. Opening a pressurized boundary creates finite outflow. Repairing the boundary and restoring an air source can bring the compartment back toward its operating state. Dust and small moving objects should reveal direction; a meter confirms the observation.

The prototype uses simplified rules. It must not imply accurate fluid dynamics, structural engineering, or thermodynamics. Ice and liquid behavior should remain consistent enough for useful prediction. A powered gravity unit is an explicit fiction of the setting. Zero-gravity liquids and rotating ship interiors require later work; they must not inherit downward falling behavior without explanation.

Heat, pressure, and electricity can eventually combine, but each new interaction needs a playable reason. The first greenhouse should work with a compact set of rules the player can discover in one visit.

## First mission: the greenhouse

The player starts in a small service ship within sight of an abandoned greenhouse station. A radio message or navigation note establishes that something inside remains alive.

The mission contains these acceptance steps:

- **M01 — Depart:** accelerate, turn, coast, and brake under direct control.
- **M02 — Dock:** reach the station with acceptable speed and alignment; receive clear feedback.
- **M03 — Board:** enter a readable service area with a breach, a frozen obstruction, and a power control.
- **M04 — Diagnose:** identify the breach and obstruction through the scene and tool feedback.
- **M05 — Restore:** patch the boundary, clear a useful route through the ice, and restore operating pressure and power. Order may differ where the rules allow it.
- **M06 — Recover:** obtain one greenhouse module only after the restoration conditions hold. Repeating the interaction must not duplicate it.
- **M07 — Build:** attach the recovered module at a valid docked position. Its appearance and mass properties change.
- **M08 — Depart again:** fly the changed vessel away and feel the handling difference.
- **M09 — Persist:** reload and retain the ship layout, recovered inventory, and completed mission state.

The design test is whether the player understands what happened, sees another approach worth trying, and cares about returning home. An attractive isolated fluid test does not complete the mission.

## Art and sound

Use crisp pixel clusters, a small astronaut, clear material silhouettes, and restrained moving detail. Near-black space and deep plum shadows make warm cream, amber light, teal equipment, and occasional vivid growth easy to read. Large planets and distant structures supply scale without competing with nearby hazards.

The ship should show use: patched paint, a cloth seat, a plant, a familiar lamp. Stations can be eerie through absence, scale, and machinery still following an old routine. Living destinations and radio characters keep the journey from becoming a sequence of empty wrecks.

Sound can mark restoration: a relay, water in pipes, a pump, a fan, then a voice. Suit audio, radio, and contact vibration offer a clear basis for exterior scenes. Any cinematic exterior sound is an artistic choice. Audio must not be required to detect a critical hazard.

## Development priorities

Complete the mission loop first. Then improve flight feel, readability, and the link between recovered parts and ship identity. Expand material interactions only after their purpose is clear. Follow with additional destinations, persistent restoration benefits, richer interiors, and structural damage.

Record what a build demonstrates and what remains approximate. Optimize measured costs that block the playable scene. Preserve the warm, personal ship and the pleasure of making a place work as the project grows.

## References

1. [Noita — official description and material-simulation FAQ](https://noitagame.com/).
2. [Petri Purho, Exploring the Tech and Design of Noita — GDC](https://www.gdcvault.com/play/1025695/Exploring-the-Tech-and-Design).
