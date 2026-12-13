extends SceneTree

## Replays the real main scene with synthetic keyboard and pointer events.
## There are no player/ship waypoint assignments or direct mission-state edits.
## Headless: godot --headless --path . --script scripts/capture_suite.gd -- --test --replay-only
## Capture: godot --path . --script scripts/capture_suite.gd -- --test --output=/absolute/directory

const MainScene = preload("res://scenes/main.tscn")
const DT := 1.0 / 60.0
var game
var replay_only := false
var output_dir := ""
var physics_steps := 0
var checks := 0
var failures := 0
var held_keys: Dictionary = {}
var mouse_held := false
var pointer := Vector2.ZERO
var stages: Array[Dictionary] = []
var assertions: Array[Dictionary] = []
var captures: Array[Dictionary] = []
var pointer_samples: Array[Dictionary] = []


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not args.has("--test"):
		push_error("Capture/replay requires -- --test to protect the player's journey save.")
		quit(2)
		return
	replay_only = args.has("--replay-only")
	for arg in args:
		if arg.begins_with("--output="):
			output_dir = arg.trim_prefix("--output=")
	if not replay_only and DisplayServer.get_name() == "headless":
		push_error("PNG capture requires a graphical display. Use --replay-only for headless functional testing.")
		quit(2)
		return
	if not replay_only and output_dir.is_empty():
		push_error("Choose an output directory with --output=/absolute/directory.")
		quit(2)
		return
	if not output_dir.is_empty():
		var error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(output_dir))
		if error != OK:
			push_error("Cannot create the replay output directory: " + str(error))
			quit(2)
			return
	game = MainScene.instantiate()
	root.add_child(game)
	game.set_process(false)
	game.set_physics_process(false)
	if not _check(game.testing and game.has_method("enter_cabin"), "main scene supplies safe test mode and the walkable cabin"):
		_finish()
		return
	await _capture("flight_start")
	if not _pilot_to_station():
		_finish()
		return
	await _capture("ship_initial")
	if not _walk_ship_x(game.interior.airlock_position.x):
		_finish()
		return
	_tap(KEY_F)
	if not _check(game.mode == "station", "walking to the ship airlock and pressing F boards Hearth Nine"):
		_finish()
		return
	_advance(30)
	await _capture("station_before")
	if not _restore_station():
		_finish()
		return
	await _capture("station_restored")
	if not _return_and_build():
		_finish()
		return
	await _capture("shipyard")
	_tap(KEY_B)
	if not _check(game.mode == "ship", "closing the shipyard returns to the cabin it was opened from"):
		_finish()
		return
	if not _visit_greenhouse():
		_finish()
		return
	await _capture("ship_interior")
	if not _return_to_cockpit_and_depart():
		_finish()
		return
	_set_key(KEY_S, true)
	_advance(90)
	_set_key(KEY_S, false)
	_check(game.ship.velocity.x < -20.0, "the upgraded ship flies away under real reverse thrust")
	await _capture("flight_upgraded")
	# Returning to the cabin while moving lets bounded assist produce actual
	# ship acceleration. The tank model receives that motion from the game.
	_tap(KEY_TAB)
	if _check(game.mode == "ship", "TAB leaves the helm for the moving ship interior"):
		var count_before: int = game.interior.water_count()
		var position_before: Vector2 = game.ship.position
		_advance(12)
		var acceleration_x := 0.0
		for tank: Dictionary in game.interior.tanks:
			acceleration_x = maxf(acceleration_x, absf(tank["effective_acceleration"].x))
		_check(game.ship.position.distance_to(position_before) > 0.1, "ship motion continues while the player is inside")
		_check(acceleration_x > 0.1, "bounded braking reaches the moving-frame tank model")
		_check(game.interior.water_count() == count_before, "the cabin motion demonstration preserves droplet count")
		await _capture("ship_inertia")
	_finish()


func _check(ok: bool, label: String) -> bool:
	checks += 1
	assertions.append({"passed": ok, "label": label, "physics_step": physics_steps})
	if not ok:
		failures += 1
		push_error("REPLAY FAIL: " + label)
	return ok


func _advance(count: int) -> void:
	for n in range(count):
		game._physics_process(DT)
		game._process(DT)
		physics_steps += 1


func _set_key(key: Key, down: bool) -> void:
	if bool(held_keys.get(key, false)) == down:
		return
	held_keys[key] = down
	var event := InputEventKey.new()
	event.keycode = key
	event.physical_keycode = key
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _tap(key: Key) -> void:
	_set_key(key, true)
	_set_key(key, false)


func _point(at: Vector2) -> bool:
	pointer = at
	var viewport: Viewport = game.get_viewport()
	# Native Viewport.get_mouse_position polls the display-server cursor;
	# headless falls back to Input's synthetic position. parse_input_event
	# does not move the OS cursor, so native polling also needs a real warp.
	# Source: godotengine/godot scene/main/viewport.cpp get_mouse_position,
	# warp_mouse, and _make_input_local; Input.parse_input_event documentation.
	var native_cursor: bool = DisplayServer.has_feature(DisplayServer.FEATURE_MOUSE)
	if native_cursor:
		viewport.warp_mouse(at)
	# _make_input_local applies the inverse final transform to event.position;
	# feed its matching window-relative position, never a desktop offset.
	var window_position: Vector2 = viewport.get_final_transform() * at
	var motion := InputEventMouseMotion.new()
	motion.window_id = root.get_window_id()
	motion.position = window_position
	motion.global_position = window_position
	Input.parse_input_event(motion)
	Input.flush_buffered_events()
	var observed: Vector2 = game.get_global_mouse_position()
	var error_pixels: float = observed.distance_to(at)
	pointer_samples.append({
		"physics_step": physics_steps, "native_cursor_warp": native_cursor,
		"requested": [at.x, at.y], "observed": [observed.x, observed.y],
		"event_window_position": [window_position.x, window_position.y],
		"error_logical_pixels": error_pixels
	})
	# X11 warps to whole native pixels. At the captured 1.5x scale that can
	# round by less than one logical pixel, well within a 5px material cell.
	return _check(error_pixels <= 1.0, "injected pointer reaches logical target %s (observed %s)" % [at, observed])


func _mouse(down: bool) -> void:
	if mouse_held == down:
		return
	mouse_held = down
	var window_position: Vector2 = game.get_viewport().get_final_transform() * pointer
	var event := InputEventMouseButton.new()
	event.window_id = root.get_window_id()
	event.position = window_position
	event.global_position = window_position
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _release_inputs() -> void:
	for key: int in held_keys.keys():
		_set_key(key as Key, false)
	_mouse(false)


func _pilot_to_station() -> bool:
	var approached := false
	for n in range(1800):
		var distance: float = game.docking_origin().x - game.ship.position.x
		var speed: float = game.ship.velocity.x
		var stats: Dictionary = game.ship.properties()
		var braking_accel: float = stats["rcs_force"] / stats["mass"]
		var stopping_distance: float = speed * speed / (2.0 * maxf(braking_accel, 0.001))
		if absf(distance) < 80.0 and game.ship.velocity.length() < 25.0:
			approached = true
			break
		var brake: bool = distance < stopping_distance + 35.0
		_set_key(KEY_SPACE, brake)
		_set_key(KEY_W, not brake and speed < 140.0)
		_advance(1)
	_release_inputs()
	if not _check(approached, "synthetic thrust and bounded braking reach a slow docking approach"):
		return false
	_tap(KEY_F)
	return _check(game.docked and game.mode == "ship", "F docks the flown vessel and places the astronaut in its cabin")


func _walk_ship_x(target: float) -> bool:
	if absf(game.ship_player.x - target) <= 0.15:
		return true
	var direction: float = signf(target - game.ship_player.x)
	var key: Key = KEY_D if direction > 0 else KEY_A
	_set_key(key, true)
	var reached := false
	for n in range(600):
		_advance(1)
		if (game.ship_player.x - target) * direction >= -0.10:
			reached = true
			break
	_set_key(key, false)
	return _check(reached, "walk through ship rooms to x=%.2f" % target)


func _walk_station_x(target: float) -> bool:
	if absf(game.player.x - target) <= 0.15:
		return true
	var direction: float = signf(target - game.player.x)
	var key: Key = KEY_D if direction > 0 else KEY_A
	_set_key(key, true)
	var reached := false
	for n in range(600):
		_advance(1)
		if (game.player.x - target) * direction >= -0.25:
			reached = true
			break
	_set_key(key, false)
	return _check(reached, "walk through station to x=%.2f" % target)


func _station_jump(right: bool) -> void:
	var key: Key = KEY_D if right else KEY_A
	_set_key(key, true)
	_tap(KEY_SPACE)
	_advance(45)
	_set_key(key, false)


func _work_on(cell: Vector2i, steps: int) -> bool:
	if not _point(game.ROOM_ORIGIN + (Vector2(cell) + Vector2(0.5, 0.5)) * game.PIXEL):
		return false
	_mouse(true)
	_advance(steps)
	_mouse(false)
	return true


func _restore_station() -> bool:
	_tap(KEY_F)
	if not _check(game.world.power_on, "F at the console restores life-support power"):
		return false
	if not _walk_station_x(39.0):
		return false
	_tap(KEY_1)
	var heat_before: float = game.world.heat_reservoir
	for y in range(36, 40):
		for x in range(42, 45):
			if not _work_on(Vector2i(x, y), 12):
				return false
	if not _check(game.world.status()["gate_clear"] and game.world.heat_reservoir < heat_before, "pointer-driven heat spends the reservoir and opens a real walking passage"):
		return false
	if not _walk_station_x(63.0):
		return false
	_station_jump(true)
	if not _check(game.player.x > 72.0, "outward jump clears the warm-machine obstacle"):
		return false
	if not _walk_station_x(83.0):
		return false
	_tap(KEY_3)
	if not _work_on(Vector2i(89, 25), 20):
		return false
	_advance(420)
	if not _check(game.world.is_restored(), "pointer-driven repair, heat, power, and elapsed time restore the station"):
		return false
	_tap(KEY_F)
	return _check(game.recovered and int(game.inventory["greenhouse"]) == 1, "F recovers exactly one greenhouse after real restoration")


func _return_and_build() -> bool:
	if not _walk_station_x(73.0):
		return false
	_station_jump(false)
	if not _check(game.player.x < 65.0, "return jump clears the warm-machine obstacle"):
		return false
	if not _walk_station_x(12.0):
		return false
	_tap(KEY_F)
	if not _check(game.mode == "ship" and game.docked, "station airlock returns the astronaut to the still-docked custom ship"):
		return false
	_tap(KEY_B)
	if not _check(game.mode == "yard", "B opens construction from the ship interior"):
		return false
	_tap(KEY_5)
	var mass_before: float = game.ship.properties()["mass"]
	if not _point(game.YARD_ORIGIN + Vector2(1, -1) * game.YARD_CELL):
		return false
	_mouse(true)
	_mouse(false)
	if not _point(Vector2(920, 450)):
		return false
	return _check(game.ship.get_module_at(Vector2i(1, -1)).get("kind") == "greenhouse" and int(game.inventory["greenhouse"]) == 0 and game.ship.properties()["mass"] > mass_before, "pointer-driven construction attaches the recovered greenhouse above the habitat")


func _climb_ship_to(target: float) -> bool:
	var direction: float = signf(target - game.ship_player.y)
	var key: Key = KEY_S if direction > 0 else KEY_W
	_set_key(key, true)
	var reached := false
	for n in range(600):
		_advance(1)
		if (game.ship_player.y - target) * direction >= -0.03:
			reached = true
			break
	_set_key(key, false)
	return _check(reached, "climb the generated ladder to feet y=%.2f" % target)


func _visit_greenhouse() -> bool:
	if not _walk_ship_x(18.0) or not _climb_ship_to(-1.1) or not _walk_ship_x(15.0):
		return false
	_advance(12)
	return _check(game.interior.module_cell_at(game.ship_player - Vector2(0, 0.2)) == Vector2i(1, -1), "the astronaut reaches the newly built greenhouse through its generated ladder")


func _return_to_cockpit_and_depart() -> bool:
	if not _walk_ship_x(18.0) or not _climb_ship_to(8.9) or not _walk_ship_x(game.interior.cockpit_position.x):
		return false
	_tap(KEY_F)
	return _check(game.mode == "flight" and not game.docked and game.mission_complete, "walking back to the cockpit and pressing F departs with the recovered greenhouse")


func _capture(stage: String) -> void:
	_release_inputs()
	var entry: Dictionary = {
		"stage": stage, "physics_step": physics_steps, "mode": game.mode,
		"ship_position": [game.ship.position.x, game.ship.position.y],
		"ship_velocity": [game.ship.velocity.x, game.ship.velocity.y],
		"station_pressure": game.world.pressure, "tool_heat_hu": game.world.heat_reservoir,
		"recovered": game.recovered, "mission_complete": game.mission_complete
	}
	stages.append(entry)
	if replay_only:
		return
	game.queue_redraw()
	await process_frame
	await RenderingServer.frame_post_draw
	var rendered: Image = root.get_texture().get_image()
	var path: String = output_dir.path_join(stage + ".png")
	var error: Error = rendered.save_png(path)
	if _check(error == OK, "save actual rendered viewport: " + stage):
		captures.append({"stage": stage, "file": path, "width": rendered.get_width(), "height": rendered.get_height(), "source": "Godot viewport pixels", "physics_step": physics_steps})


func _finish() -> void:
	_release_inputs()
	var manifest := {
		"schema_version": 1, "engine": Engine.get_version_info()["string"],
		"display_driver": DisplayServer.get_name(), "replay_only": replay_only,
		"viewport": {
			"window_size": [root.size.x, root.size.y],
			"visible_size": [root.get_visible_rect().size.x, root.get_visible_rect().size.y],
			"content_scale_size": [root.content_scale_size.x, root.content_scale_size.y],
			"content_scale_mode": root.content_scale_mode
		},
		"success": failures == 0, "checks_passed": checks - failures, "checks_total": checks,
		"fixed_step_seconds": DT, "physics_steps": physics_steps,
		"method": "Actual main scene advanced at fixed steps with Input.parse_input_event keyboard and pointer events; native mouse polling is synchronized using Viewport.warp_mouse. No player/ship waypoint assignments or direct restoration/reward edits.",
		"limitations": ["Automated scripted replay, not a human control playtest", "Simulation steps are explicit; elapsed wall time is not a real-time performance benchmark", "PNG files, when present, contain actual Godot viewport pixels; no generated concept art is substituted"],
		"stages": stages, "captures": captures, "assertions": assertions,
		"pointer_samples": pointer_samples
	}
	if not output_dir.is_empty():
		var file := FileAccess.open(output_dir.path_join("capture_manifest.json"), FileAccess.WRITE)
		if file != null:
			file.store_string(JSON.stringify(manifest, "  "))
			file.close()
		else:
			push_error("Could not write capture manifest.")
			failures += 1
	print("SUNWAKE scripted replay: %d/%d checks passed; %d fixed steps; %d actual viewport captures." % [checks - failures, checks, physics_steps, captures.size()])
	if game != null:
		game.free()
	quit(1 if failures > 0 else 0)
