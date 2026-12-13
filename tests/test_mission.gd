extends SceneTree

## Headless integration of the actual main scene and its model boundaries.
## Player positions are moved directly for console/tool reach. This verifies
## mission rules and one collider traversal, not a human input/visual playtest.
## Run after editor import:
## godot --headless --path . --script tests/test_mission.gd -- --test

const MainScene = preload("res://scenes/main.tscn")
const TEST_PATH := "user://sunwake_test_mission.json"
const DT := 1.0 / 60.0
var failures := 0
var checks := 0
var game


func _init() -> void:
	call_deferred("_run")


func check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error("FAIL: " + label)


func _run() -> void:
	# Refuse to instantiate the scene unless its real-save safeguards are on.
	if not OS.get_cmdline_user_args().has("--test"):
		push_error("Pass -- --test so this suite never loads or autosaves a user's journey.")
		quit(2)
		return
	_cleanup_test_files()
	game = MainScene.instantiate()
	root.add_child(game)
	game.set_process(false)
	game.set_physics_process(false)
	check(game.testing, "main scene recognizes the no-autosave test flag")
	check(game.mode == "flight" and not game.docked, "a new journey starts in direct flight")
	_test_flight_and_docking()
	_test_extended_docking_and_collision()
	_test_restoration_and_recovery()
	_test_construction_and_departure()
	_test_snapshot_validation()
	_test_file_save_and_load()
	_cleanup_test_files()
	check(not FileAccess.file_exists(TEST_PATH) and not FileAccess.file_exists(TEST_PATH + ".tmp") and not FileAccess.file_exists(TEST_PATH + ".bak"), "suite removes only its own test save and companions")
	game.free()
	print("Mission integration: %d/%d checks passed" % [checks - failures, checks])
	print("Scope: real main-scene APIs, fixed simulation steps, synthetic flight input, direct station positioning; no visual/manual play claim.")
	quit(1 if failures > 0 else 0)


func _press(key: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.keycode = key
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _test_flight_and_docking() -> void:
	var initial_position: Vector2 = game.ship.position
	var initial_tick: int = game.world.tick
	_press(KEY_W, true)
	for n in range(60):
		game._physics_process(DT)
	_press(KEY_W, false)
	check(game.ship.velocity.x > 10.0, "main flight input produces forward velocity")
	check(game.ship.position.x > initial_position.x + 5.0, "flight advances the actual vessel position")
	check(game.world.tick > initial_tick, "shared fixed-step simulation advances during flight")
	game.ship.position = Vector2(80, 150)
	game.ship.velocity = Vector2.ZERO
	game.ship.angle = 0.0
	game.ship.angular_velocity = 0.0
	check(not game.interact() and not game.docked, "docking rejects an out-of-range ship")
	game.ship.position = game.docking_origin()
	game.ship.velocity = Vector2(36, 0)
	check(not game.dock_ship() and not game.docked, "docking rejects excessive approach speed")
	game.ship.velocity = Vector2.ZERO
	game.ship.angular_velocity = 0.36
	check(not game.dock_ship() and not game.docked, "docking rejects excessive spin")
	game.ship.angular_velocity = 0.0
	game.ship.angle = 0.46
	check(not game.dock_ship() and not game.docked, "docking rejects a misaligned hull")
	game.ship.angle = 0.0
	check(game.interact(), "flight interaction docks at a valid beacon approach")
	check(game.mode == "ship" and game.docked, "successful docking enters the ship cabin")
	check(game.ship.velocity == Vector2.ZERO and game.ship.angular_velocity == 0.0, "dock constraint cancels free flight velocities")
	check(game.ship.position == game.docking_origin(), "dock constraint positions the ship at its layout-aware collar")
	check(game.interior.matches_layout(game.ship.modules), "docked walking rooms match the authoritative vessel layout")
	check(game.ship_player == game.interior.spawn_position(), "docking places the astronaut at a valid cockpit spawn")
	check(not game.board_station(), "boarding is rejected while the astronaut is away from the airlock")
	check(_walk_cabin_to(game.interior.airlock_position.x), "keyboard walking reaches the ship airlock")
	check(game.interact() and game.mode == "station", "airlock interaction boards the station from the cabin")
	game.player = game.PLANT_CRATE
	check(not game.recover_greenhouse() and int(game.inventory["greenhouse"]) == 0, "the seed bank cannot be recovered before restoration")


func _test_extended_docking_and_collision() -> void:
	var before: Dictionary = game.snapshot().duplicate(true)
	game.mode = "yard"
	var station_left: float = game.STATION.x - 200.0
	check(game.build_module("cargo", Vector2i(2, 0)), "forward cargo at x2 installs while docked")
	check(game.ship.position == game.docking_origin() and game.ship.position.x < game.DOCK.x, "first forward room moves the construction origin back to its safe berth")
	check(_ship_right_edge() < station_left, "x2 cargo and the whole docked hull remain left of the station")
	check(game.build_module("cargo", Vector2i(3, 0)), "second forward cargo at x3 installs while docked")
	check(game.ship.position == game.docking_origin(), "second forward room updates the berth origin again")
	check(_ship_right_edge() < station_left, "x3 cargo and the whole docked hull remain left of the station")
	var docked_right: float = _ship_right_edge()
	check(game.depart(), "the extended vessel can depart its adjusted berth")
	check(_ship_right_edge() < station_left and _ship_right_edge() < docked_right, "departure moves the complete extended hull away from the station")
	# One 60 Hz main-scene physics step would cross the entire station if the
	# collider only checked the final position. Keep rocks outside this line.
	game.ship.position = Vector2(450, 80)
	game.ship.velocity = Vector2(60000, 0)
	game.ship.angle = 0.0
	game.ship.angular_velocity = 0.0
	game.ship.assist = false
	var start_x: float = game.ship.position.x
	game._physics_process(DT)
	check(game.ship.position.x > start_x and _ship_right_edge() < station_left, "full-game swept collision stops a fast extended hull before it crosses the station")
	check(game.ship.velocity.x <= 0.0, "station impact reverses incoming flight velocity")
	check(game.toast.contains("Hull contact"), "the swept station impact reaches gameplay collision feedback")
	check(game.apply_snapshot(before) and game.snapshot() == before, "collision regression scenario restores the original docked mission atomically")


func _ship_right_edge() -> float:
	var right_edge := -INF
	for module: Dictionary in game.ship.modules:
		var center: Vector2 = Vector2(module["cell"]) * game.ShipModel.CELL_SIZE
		for corner: Vector2 in [Vector2(-20, -14), Vector2(20, -14), Vector2(-20, 14), Vector2(20, 14)]:
			right_edge = maxf(right_edge, (game.ship.position + (center + corner).rotated(game.ship.angle)).x)
	return right_edge


func _test_restoration_and_recovery() -> void:
	game.player = Vector2(18, 36)
	game.tool = "patch"
	var before_breach: int = game.world.status()["breach_cells"]
	check(not game.use_tool(Vector2i(89, 25), DT), "tool use rejects an out-of-reach target")
	check(game.world.status()["breach_cells"] == before_breach, "rejected tool use does not repair remote cells")
	game.player = game.POWER_SWITCH
	check(game.interact() and game.world.power_on, "station interaction powers the actual life-support model")
	game.player = Vector2(39, 39.8)
	game.tool = "heat"
	var initial_heat: float = game.world.heat_reservoir
	var successful_transfers := 0
	# Melt the ground-level opening with real bounded tool energy. No cell or
	# temperature is replaced directly to complete the restoration condition.
	for y in range(36, 40):
		for x in range(42, 45):
			for n in range(12):
				if game.use_tool(Vector2i(x, y), DT):
					successful_transfers += 1
				game.world.step(DT)
	check(successful_transfers > 0 and game.world.heat_reservoir < initial_heat, "reachable heat tool spends the finite store")
	check(game.world.status()["gate_clear"], "real heat and phase changes clear the ice passage")
	check(not game._player_blocked(Vector2(43, 39.8)), "the opened passage fits the actual astronaut collider")
	game.player = Vector2(39, 39.8)
	game._move_player_axis(8.0, true)
	check(game.player.x > 45.5, "the actual horizontal movement code crosses the thawed gate")
	check(not game.world.is_restored(), "an open hull still prevents restoration after the gate clears")
	game.player = Vector2(83, 39.8)
	game.tool = "patch"
	for n in range(20):
		game.use_tool(Vector2i(89, 25), DT)
		game.world.step(DT)
	check(game.world.status()["breach_cells"] == 0, "reachable patch tool repairs every initial breach cell")
	for n in range(420):
		game.world.step(DT)
	check(game.world.pressure >= 0.75 and game.world.pressure <= 1.0, "sealed powered compartment reaches bounded operating pressure")
	check(game.world.is_restored(), "actual materials, pressure, and power satisfy restoration")
	game.player = game.PLANT_CRATE
	check(game.interact(), "interacting at the restored seed bank grants its reward")
	check(game.recovered and int(game.inventory["greenhouse"]) == 1, "recovery records exactly one greenhouse in inventory")
	check(not game.interact(), "a repeated seed-bank interaction is rejected")
	check(int(game.inventory["greenhouse"]) == 1, "repeated recovery cannot duplicate the module")


func _test_construction_and_departure() -> void:
	game.mode = "yard"
	var initial_layout: Dictionary = game.ship.to_dict()
	var initial_inventory: Dictionary = game.inventory.duplicate(true)
	check(not game.build_module("greenhouse", Vector2i(8, 4)), "builder rejects a disconnected placement")
	check(game.inventory == initial_inventory and game.ship.to_dict() == initial_layout, "disconnected placement spends nothing and leaves layout intact")
	check(not game.build_module("greenhouse", Vector2i(0, 0)), "builder rejects an occupied cell")
	check(game.inventory == initial_inventory and game.ship.to_dict() == initial_layout, "occupied placement spends nothing and leaves layout intact")
	var before_mass: float = game.ship.properties()["mass"]
	var before_count: int = game.ship.modules.size()
	check(game.build_module("greenhouse", Vector2i(2, 0)), "a recovered greenhouse attaches at a connected free cell")
	check(game.ship.modules.size() == before_count + 1 and game.ship.get_module_at(Vector2i(2, 0)).get("kind") == "greenhouse", "accepted construction changes the authoritative layout")
	check(game.ship.properties()["mass"] > before_mass, "the attached greenhouse adds actual flight mass")
	check(int(game.inventory["greenhouse"]) == 0, "accepted construction consumes exactly one recovered module")
	check(not game.build_module("greenhouse", Vector2i(3, 0)), "depleted module inventory cannot build another greenhouse")
	check(game.remove_module(Vector2i(2, 0)), "dockside removal returns a removable greenhouse")
	check(int(game.inventory["greenhouse"]) == 1 and game.ship.modules.size() == before_count, "removal refunds exactly the module that existed")
	check(game.build_module("greenhouse", Vector2i(1, -1)), "refunded greenhouse can be installed above the habitat")
	game.mode = "station"
	game.player = Vector2(12, 39.8)
	check(game.interact() and game.mode == "ship" and game.docked, "station airlock returns to the docked ship after construction")
	_test_walkable_greenhouse()
	check(_walk_cabin_to(game.interior.cockpit_position.x), "keyboard walking returns to the flight seat")
	check(game.interact(), "the cockpit interaction departs after construction")
	check(not game.docked and game.mode == "flight", "departure restores the flight state")
	check(game.mission_complete and game.recovered, "departing with an installed recovered greenhouse completes the mission")
	check(game._has_module("greenhouse"), "the recovered room remains on the departing vessel")
	var cargo_count: int = int(game.inventory["cargo"])
	check(not game.build_module("cargo", Vector2i(3, 0)), "building is unavailable while undocked")
	check(int(game.inventory["cargo"]) == cargo_count, "undocked build rejection preserves spare parts")
	_test_motion_inside_cabin()


func _frames(count: int) -> void:
	for n in range(count):
		game._physics_process(DT)


func _walk_cabin_to(target: float) -> bool:
	var direction: float = signf(target - game.ship_player.x)
	if absf(target - game.ship_player.x) < 0.15:
		return true
	var key: Key = KEY_D if direction > 0 else KEY_A
	_press(key, true)
	var reached := false
	for n in range(600):
		_frames(1)
		if (game.ship_player.x - target) * direction >= -0.1:
			reached = true
			break
	_press(key, false)
	return reached


func _climb_cabin_to(target: float) -> bool:
	var direction: float = signf(target - game.ship_player.y)
	var key: Key = KEY_S if direction > 0 else KEY_W
	_press(key, true)
	var reached := false
	for n in range(600):
		_frames(1)
		if (game.ship_player.y - target) * direction >= -0.03:
			reached = true
			break
	_press(key, false)
	return reached


func _test_walkable_greenhouse() -> void:
	check(game.interior.matches_layout(game.ship.modules), "construction rebuilds walkable rooms from the changed ship layout")
	check(_walk_cabin_to(18.0), "keyboard walking reaches the generated habitat ladder")
	check(_climb_cabin_to(-1.1), "holding W climbs through the generated upper-room hatch")
	check(_walk_cabin_to(15.0), "keyboard walking leaves the ladder onto the greenhouse floor")
	_frames(12)
	check(game.interior.module_cell_at(game.ship_player - Vector2(0, 0.2)) == Vector2i(1, -1), "the astronaut occupies the greenhouse that was actually installed")
	var upstairs: Dictionary = game.snapshot().duplicate(true)
	check(upstairs["schema_version"] == 2 and upstairs["resume_mode"] == "ship", "version two snapshot records the interior view and walking position")
	var decoded: Variant = JSON.parse_string(JSON.stringify(upstairs))
	check(decoded is Dictionary and game.apply_snapshot(decoded), "an upstairs cabin save survives JSON serialization")
	check(game.snapshot() == upstairs, "cabin snapshot restores player position and every onboard droplet")
	var water_before: int = game.interior.water_count()
	_press(KEY_G, true)
	_press(KEY_G, false)
	_frames(3)
	check(not game.interior.gravity_enabled, "G toggles the onboard tank gravity device")
	var acceleration_sum := 0.0
	for tank: Dictionary in game.interior.tanks:
		acceleration_sum += tank["effective_acceleration"].length()
	check(acceleration_sum < 0.001, "disabled tank gravity removes acceleration in a stationary docked cabin")
	check(game.interior.water_count() == water_before, "changing tank gravity preserves its droplet count")
	_press(KEY_G, true)
	_press(KEY_G, false)
	_frames(3)
	check(game.interior.gravity_enabled, "G restores the tank gravity device")
	check(_walk_cabin_to(18.0) and _climb_cabin_to(8.9), "holding S returns through the same ladder to the lower deck")


func _test_motion_inside_cabin() -> void:
	_press(KEY_S, true)
	_frames(60)
	_press(KEY_S, false)
	check(game.ship.velocity.x < -20.0, "the completed ship gains speed under reverse thrust")
	_press(KEY_TAB, true)
	_press(KEY_TAB, false)
	check(game.mode == "ship" and not game.docked, "TAB enters the cabin during flight")
	check(not game.board_station(), "an undocked ship cannot board the station")
	var position_before: Vector2 = game.ship.position
	var water_before: int = game.interior.water_count()
	_frames(12)
	check(game.ship.position.distance_to(position_before) > 0.1, "the ship continues moving while the player walks inside")
	check(game.last_world_acceleration.x > 0.1, "force-bounded cabin assistance produces real braking acceleration")
	var response := 0.0
	for tank: Dictionary in game.interior.tanks:
		response = maxf(response, absf(tank["effective_acceleration"].x))
	check(response > 0.1 and game.interior.water_count() == water_before, "ship acceleration reaches the onboard experiment without losing droplets")
	check(game.interact() and game.mode == "flight", "F at the flight seat resumes piloting without another docking transition")


func _test_snapshot_validation() -> void:
	var expected: Dictionary = game.snapshot().duplicate(true)
	var decoded: Variant = JSON.parse_string(JSON.stringify(expected))
	game.ship.position = Vector2(-40, 20)
	game.world.toggle_power()
	game.inventory["cargo"] = 0
	check(decoded is Dictionary and game.apply_snapshot(decoded), "whole-mission snapshot survives ordinary JSON encoding")
	check(game.snapshot() == expected, "snapshot restores ship, material world, mission, and inventory together")
	var malformed: Dictionary = expected.duplicate(true)
	malformed["schema_version"] = 99
	_expect_rejected(malformed, "unknown save schema")
	for invalid_version: Variant in [true, 2.5, INF]:
		malformed = expected.duplicate(true)
		malformed["schema_version"] = invalid_version
		_expect_rejected(malformed, "invalid schema type/value " + str(invalid_version))
	malformed = expected.duplicate(true)
	malformed["inventory"]["cargo"] = -1
	_expect_rejected(malformed, "negative module inventory")
	malformed = expected.duplicate(true)
	malformed["world"]["cells"][0] = 99
	_expect_rejected(malformed, "invalid nested material")
	malformed = expected.duplicate(true)
	malformed["ship"]["modules"][0]["kind"] = "unregistered_engine"
	_expect_rejected(malformed, "unknown nested ship module")
	malformed = expected.duplicate(true)
	malformed["player"] = [NAN, 20]
	_expect_rejected(malformed, "non-finite player position")
	malformed = expected.duplicate(true)
	malformed["recovered"] = false
	_expect_rejected(malformed, "completed mission with unearned installed greenhouse")
	malformed = expected.duplicate(true)
	malformed["inventory"]["greenhouse"] = 1
	_expect_rejected(malformed, "duplicate recovered greenhouse in the ownership ledger")
	malformed = expected.duplicate(true)
	malformed["inventory"]["unregistered_cargo"] = 1
	_expect_rejected(malformed, "unknown inventory entry")
	malformed = expected.duplicate(true)
	malformed["docked"] = true
	_expect_rejected(malformed, "docked state with a freely departing vessel pose")
	malformed = expected.duplicate(true)
	malformed["ship_player"] = [NAN, 9]
	_expect_rejected(malformed, "non-finite cabin player position")
	malformed = expected.duplicate(true)
	malformed["ship_player"] = [999, 9]
	_expect_rejected(malformed, "cabin player outside the generated hull")
	malformed = expected.duplicate(true)
	malformed["resume_mode"] = "yard"
	_expect_rejected(malformed, "unsupported saved view")
	malformed = expected.duplicate(true)
	malformed["resume_mode"] = "station"
	_expect_rejected(malformed, "station view while the vessel is undocked")
	malformed = expected.duplicate(true)
	malformed["interior"]["modules"][0]["cell"] = [8, 4]
	_expect_rejected(malformed, "interior layout that disagrees with the flight vessel")
	malformed = expected.duplicate(true)
	malformed["interior"]["tanks"][0]["positions"].pop_back()
	_expect_rejected(malformed, "missing onboard droplet in a saved tank")
	var legacy: Dictionary = expected.duplicate(true)
	legacy["schema_version"] = 1
	legacy.erase("interior")
	legacy.erase("ship_player")
	legacy.erase("resume_mode")
	var legacy_json: Variant = JSON.parse_string(JSON.stringify(legacy))
	check(legacy_json is Dictionary and game.apply_snapshot(legacy_json), "version one JSON journey migrates by deriving its missing interior")
	check(game.ship.to_dict() == expected["ship"] and game.world.to_dict() == expected["world"] and game.inventory == expected["inventory"], "version one migration preserves vessel, station, and inventory")
	check(game.interior.matches_layout(game.ship.modules) and game.ship_player == game.interior.spawn_position(), "legacy migration supplies matching rooms and a safe cockpit position")
	check(game.mode == "flight" and game.snapshot()["schema_version"] == 2, "legacy undocked journey resumes in flight and writes the current schema")
	check(game.apply_snapshot(expected), "current version snapshot restores after the migration regression")


func _expect_rejected(data: Dictionary, label: String) -> void:
	var unchanged: Dictionary = game.snapshot().duplicate(true)
	check(not game.apply_snapshot(data), label + " is rejected")
	check(game.snapshot() == unchanged, label + " cannot partially mutate the live mission")


func _test_file_save_and_load() -> void:
	var expected: Dictionary = game.snapshot().duplicate(true)
	check(game.save_game(TEST_PATH, false), "actual save API writes the isolated test file")
	check(FileAccess.file_exists(TEST_PATH) and not FileAccess.file_exists(TEST_PATH + ".tmp"), "successful save leaves a final file rather than a pending temporary")
	var disk_data: Variant = JSON.parse_string(FileAccess.get_file_as_string(TEST_PATH))
	check(disk_data is Dictionary and disk_data.get("schema_version") == 2, "saved file contains a version-two JSON mission")
	game.ship.position = Vector2(5, -200)
	game.inventory["cargo"] = 0
	check(game.load_game(TEST_PATH), "actual load API accepts the valid test file")
	check(game.snapshot() == expected, "file save/load restores the whole prior mission")
	check(game.save_game(TEST_PATH, false), "repeated save safely replaces the test file")
	check(FileAccess.file_exists(TEST_PATH + ".bak"), "replacement save retains its previous test-file backup")
	var backup_data: Variant = JSON.parse_string(FileAccess.get_file_as_string(TEST_PATH + ".bak"))
	check(backup_data is Dictionary and backup_data.get("schema_version") == 2, "test backup contains a complete prior snapshot")
	var corrupt_file := FileAccess.open(TEST_PATH, FileAccess.WRITE)
	if corrupt_file == null:
		check(false, "test can create its isolated malformed save")
		return
	corrupt_file.store_string("{broken test save")
	corrupt_file.close()
	var unchanged: Dictionary = game.snapshot().duplicate(true)
	check(not game.load_game(TEST_PATH), "file loader rejects malformed JSON")
	check(game.snapshot() == unchanged, "malformed file load preserves the live mission")
	check(FileAccess.get_file_as_string(TEST_PATH) == "{broken test save", "failed load does not overwrite the malformed file")
	_test_default_save_block()


func _test_default_save_block() -> void:
	# Exercise the refusal guard directly. We never create/corrupt/delete the
	# real journey file merely to trigger a failed default-path load.
	var unchanged: Dictionary = game.snapshot().duplicate(true)
	var original_files: Dictionary = _default_save_signatures()
	game.save_blocked = true
	check(not game.save_game(game.SAVE_PATH, false), "blocked default save refuses before opening a write file")
	check(game.snapshot() == unchanged and game.save_blocked, "refused default save preserves live state and its protection flag")
	check(_default_save_signatures() == original_files, "blocked save does not alter the default journey, temporary, or backup file")
	check(game.save_game(TEST_PATH, false), "save protection still permits an explicit alternate test path")
	check(_default_save_signatures() == original_files, "alternate-path save leaves every default-path file untouched")
	game.new_journey()
	check(not game.save_blocked, "an explicit new journey clears the overwrite protection")
	check(_default_save_signatures() == original_files, "starting a new journey does not itself write the default file")
	check(game.apply_snapshot(unchanged), "the regression check restores the completed in-memory mission")


func _default_save_signatures() -> Dictionary:
	var signatures: Dictionary = {}
	for suffix in ["", ".tmp", ".bak"]:
		var path: String = game.SAVE_PATH + suffix
		var exists: bool = FileAccess.file_exists(path)
		signatures[suffix] = {"exists": exists, "sha256": FileAccess.get_sha256(path) if exists else ""}
	return signatures


func _cleanup_test_files() -> void:
	for suffix in ["", ".tmp", ".bak"]:
		var path: String = TEST_PATH + suffix
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
