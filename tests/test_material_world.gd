extends SceneTree

const World = preload("res://scripts/material_world.gd")
var failures: int = 0
var checks: int = 0


func _init() -> void:
	call_deferred("_run")


func check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error("FAIL: " + label)


func _run() -> void:
	_test_replay()
	_test_mass_and_energy()
	_test_phase_and_budget()
	_test_pressure_and_recovery()
	_test_snapshot()
	print("Material simulation: %d/%d checks passed" % [checks - failures, checks])
	quit(1 if failures > 0 else 0)


func _scenario(world) -> void:
	for n in range(240):
		if n < 90:
			world.apply_tool(Vector2i(43, 36), "heat", 1.0 / 60.0)
		elif n < 120:
			world.apply_tool(Vector2i(68, 38), "cool", 1.0 / 60.0)
		elif n < 160:
			world.apply_tool(Vector2i(89, 25), "patch", 1.0 / 60.0)
		if n == 160:
			world.toggle_power()
		world.step(1.0 / 60.0)


func _test_replay() -> void:
	var first = World.new()
	_scenario(first)
	var expected: Dictionary = first.to_dict()
	first.reset()
	_scenario(first)
	check(first.to_dict() == expected, "reset plus identical inputs reproduces complete state")
	var second = World.new()
	_scenario(second)
	check(second.to_dict() == expected, "independent instances reproduce complete state")


func _test_mass_and_energy() -> void:
	var world = World.new()
	var before: Dictionary = world.status()
	var initial_cells: PackedByteArray = world.cells.duplicate()
	for n in range(600):
		world.step(1.0 / 60.0)
	var after: Dictionary = world.status()
	check(after.water_cells + after.ice_cells == before.water_cells + before.ice_cells, "flow and phase changes conserve water plus ice cell mass")
	check(world.cells != initial_cells, "liquid actually transports through the world")
	check(absf(after.combined_heat - before.combined_heat) < 0.05, "pairwise conduction and transport conserve modeled heat")


func _test_phase_and_budget() -> void:
	var world = World.new()
	# An isolated sample makes the latent heat test independent of transport.
	world.set_cell(3, 3, World.ICE, -10.0)
	var before: float = world.status().combined_heat
	world.apply_tool(Vector2i(3, 3), "heat", 0.04) # 20 HU: sensible heat + partial melt.
	check(world.get_cell(3, 3) == World.ICE, "warming to zero does not skip latent heat")
	world.apply_tool(Vector2i(3, 3), "heat", 0.06)
	check(world.get_cell(3, 3) == World.WATER, "enough finite heat melts ice")
	world.apply_tool(Vector2i(3, 3), "cool", 0.12)
	check(world.get_cell(3, 3) == World.ICE, "cooling recovers latent heat and freezes water")
	check(absf(world.status().combined_heat - before) < 0.01, "heat and cool transfer energy to and from the finite store")
	world.heat_reservoir = 3.0
	world.set_cell(3, 3, World.ICE, -20.0)
	world.apply_tool(Vector2i(3, 3), "heat", 0.25)
	check(is_equal_approx(world.heat_reservoir, 0.0), "heating cannot overspend its reservoir")
	check(is_equal_approx(world.temperatures[world.index(3, 3)], -17.0), "an almost empty store transfers only available heat")
	var depleted: Dictionary = world.apply_tool(Vector2i(3, 3), "heat", 0.25)
	check(not depleted.ok, "empty heat store gives a useful failure")
	world.heat_reservoir = world.total_tool_capacity - 2.0
	world.set_cell(3, 3, World.METAL, 30.0)
	world.apply_tool(Vector2i(3, 3), "cool", 0.25)
	check(is_equal_approx(world.heat_reservoir, world.total_tool_capacity), "cooling cannot exceed storage capacity")
	check(is_equal_approx(world.temperatures[world.index(3, 3)], 28.0), "full storage cannot silently discard removed heat")
	world.heat_reservoir = 1000.0
	world.set_cell(3, 3, World.METAL, World.MAX_TEMP - 1.0)
	before = world.status().combined_heat
	world.apply_tool(Vector2i(3, 3), "heat", 0.25)
	check(world.temperatures[world.index(3, 3)] <= World.MAX_TEMP, "temperature limit is respected")
	check(absf(world.status().combined_heat - before) < 0.01, "temperature clamping does not destroy transferred heat")


func _test_pressure_and_recovery() -> void:
	var world = World.new()
	var initial_pressure: float = world.pressure
	world.toggle_power()
	for n in range(180):
		world.step(1.0 / 60.0)
	check(world.pressure >= 0.0 and world.pressure < initial_pressure, "open breach loses finite, bounded pressure even with power")
	var empty_spot: int = world.get_cell(30, 20)
	var denied: Dictionary = world.apply_tool(Vector2i(30, 20), "patch", 0.25)
	check(not denied.ok and world.get_cell(30, 20) == empty_spot, "patch cannot fabricate a wall inside arbitrary empty space")
	for n in range(20):
		world.apply_tool(Vector2i(89, 25), "patch", 1.0 / 60.0)
	check(world.status().breach_cells == 0, "patch repairs the known hull breach")
	for n in range(360):
		world.step(1.0 / 60.0)
	check(world.pressure >= 0.75 and world.pressure <= 1.0, "sealed powered compartment recovers bounded pressure")
	check(not world.is_restored(), "pressure alone cannot complete recovery through blocked ice")
	# Thaw a four-cell-high passage with the actual finite heat tool.
	for y in range(36, 40):
		for x in range(42, 45):
			for n in range(12):
				world.apply_tool(Vector2i(x, y), "heat", 1.0 / 60.0)
				world.step(1.0 / 60.0)
	check(world.status().gate_clear, "initial heat supply can open an astronaut-height passage")
	check(world.is_restored(), "repair, power, and actual ice passage complete recovery")
	for n in range(10):
		world.apply_tool(Vector2i(89, 25), "cut", 1.0 / 60.0)
	check(not world.is_restored(), "a new hull breach makes restoration false")
	world.pressure = 0.0
	for n in range(120):
		world.step(1.0 / 60.0)
	check(is_equal_approx(world.pressure, 0.0), "empty breached compartment does not generate negative pressure")


func _test_snapshot() -> void:
	var original = World.new()
	_scenario(original)
	# Snapshot encoding also preserves scalar doubles through ordinary JSON.
	var save_text: String = JSON.stringify(original.to_dict())
	var decoded: Variant = JSON.parse_string(save_text)
	var restored = World.new()
	check(decoded is Dictionary and restored.from_dict(decoded), "complete material snapshot survives JSON encoding")
	check(restored.to_dict() == original.to_dict(), "snapshot restores latent heat and simulation accumulators")
	for n in range(120):
		original.step(1.0 / 60.0)
		restored.step(1.0 / 60.0)
	check(restored.to_dict() == original.to_dict(), "restored snapshot continues the same deterministic simulation")
	var unchanged: Dictionary = restored.to_dict()
	var bad: Dictionary = unchanged.duplicate(true)
	bad["cells"][0] = 99
	check(not restored.from_dict(bad) and restored.to_dict() == unchanged, "invalid material save fails without mutating live state")
	bad = unchanged.duplicate(true)
	bad["temperatures"][0] = NAN
	check(not restored.from_dict(bad) and restored.to_dict() == unchanged, "non-finite temperature save is rejected atomically")
	bad = unchanged.duplicate(true)
	bad["heat_reservoir"] = World.TOOL_CAPACITY + 1.0
	check(not restored.from_dict(bad) and restored.to_dict() == unchanged, "out-of-capacity reservoir save is rejected atomically")
	bad = unchanged.duplicate(true)
	bad["pressure"] = -0.1
	check(not restored.from_dict(bad) and restored.to_dict() == unchanged, "invalid pressure save is rejected atomically")
	bad = unchanged.duplicate(true)
	bad["thermal_energy"][0] = 8.0
	check(not restored.from_dict(bad) and restored.to_dict() == unchanged, "inconsistent phase/energy save is rejected atomically")
	bad = unchanged.duplicate(true)
	bad["cells"][0] = World.ICE
	bad["temperatures"][0] = 0.0
	bad["thermal_energy"][0] = World.LATENT_HEAT + 2.0
	check(not restored.from_dict(bad) and restored.to_dict() == unchanged, "ice cannot load with an already fully melted energy state")
	bad = unchanged.duplicate(true)
	bad["scalar_bits"] = "not a valid precision payload"
	check(not restored.from_dict(bad) and restored.to_dict() == unchanged, "malformed exact scalar payload is rejected atomically")
	bad = unchanged.duplicate(true)
	bad["cells"].pop_back()
	check(not restored.from_dict(bad) and restored.to_dict() == unchanged, "truncated snapshot is rejected atomically")
