# SUNWAKE development

## Accepted direction

Rob approved the name SUNWAKE, the pixel material simulation aesthetic, a small warm ship restoring forgotten space habitats, actual piloted space flight, and progressive construction of a unique ship. Preserve those goals together. The ship is a persistent place and a physical craft.

Read README.md, docs/GAME_DESIGN.md, docs/ARCHITECTURE.md, and docs/STATUS.md before extending the prototype. The current status document is the source for measured results and known omissions. Concept art shows the intended art direction, not the fidelity of the current executable.

## Development approach

- Keep a runnable end-to-end mission: fly, dock, restore, recover, attach, depart, save and reload.
- Prefer an integrated playable improvement to a growing set of disconnected demos.
- Use the current project and check its actual files before choosing new dependencies or replacing systems.
- Treat simulation approximations as explicit design choices. Do not describe compartment pressure as CFD or a coarse pixel model as accurate continuum mechanics.
- Keep gameplay physics at a fixed step. Record hardware, workload, resolution, and timing method for performance claims. Do not promise cross-platform determinism from a same-machine test.
- Test meaningful risks: material/energy accounting, force-limited flight, topology validation, persistent state, and complete mission transitions.
- Maintain clear file ownership when multiple agents work in parallel. Inspect the current branch and working tree before committing. Preserve other work.
- Do not assign a project license or reuse third-party code/assets without recording the source and applicable terms.

## Local verification

Use Godot's installed version as the reference and report it. The README contains the exact import, test, and launch commands. Keep generated caches, exports, temporary captures, and test saves out of git.
