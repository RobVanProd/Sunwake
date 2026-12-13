extends Node2D

## SUNWAKE's playable restoration loop, modular walking interior, and bounded
## onboard droplet experiment. Large moving material grids remain future work.
const ShipModel = preload("res://scripts/ship_model.gd")
const MaterialWorld = preload("res://scripts/material_world.gd")
const FlightCollision = preload("res://scripts/flight_collision.gd")
const ShipInterior = preload("res://scripts/ship_interior.gd")
const SIZE := Vector2(960, 540)
const STATION := Vector2(940, 80)
const DOCK := Vector2(660, 150)
const ROOM_ORIGIN := Vector2(398, 154)
const PIXEL := 5.0
const YARD_ORIGIN := Vector2(436, 270)
const YARD_CELL := Vector2(38, 30)
const POWER_SWITCH := Vector2(24, 35)
const PLANT_CRATE := Vector2(78, 35)
const SAVE_PATH := "user://sunwake_v1.json"
const BUILD_KINDS := ["habitat", "cargo", "engine", "radiator", "greenhouse"]
const INK := Color("100e1d")
const CREAM := Color("e9d9b6")
const MUTED := Color("9c9aaa")
const TEAL := Color("76c9b9")
const AMBER := Color("edb475")
const ROSE := Color("d68491")

var ship = ShipModel.new()
var world = MaterialWorld.new()
var interior = ShipInterior.new()
var ship_player := Vector2(3, 9)
var ship_player_velocity := Vector2.ZERO
var ship_grounded := false
var ship_climbing := false
var ship_facing := 1.0
var ship_jump_cooldown := 0.0
var yard_return_mode := "ship"
var last_world_acceleration := Vector2.ZERO
var last_angular_acceleration := 0.0
var planet_texture: Texture2D
var mode := "flight"
var docked := false
var recovered := false
var mission_complete := false
var inventory := {"habitat": 1, "cargo": 2, "engine": 1, "radiator": 1, "greenhouse": 0}
var player := Vector2(18, 36)
var player_velocity := Vector2.ZERO
var grounded := false
var facing := 1.0
var tool := "heat"
var selected_kind := "habitat"
var camera := Vector2(100, 150)
var elapsed := 0.0
var toast := "A garden is still alive at Hearth Nine. Bring it home."
var toast_time := 8.0
var paused := false
var help_open := false
var simulation_steps := 0
var controls: Dictionary = {}
var stars: Array[Vector3] = []
var rocks: Array[Vector3] = [Vector3(340, -100, 46), Vector3(500, 390, 67), Vector3(1240, -180, 90), Vector3(-250, 300, 65)]
var font: Font
var testing := false
var capture_path := ""
var capture_frame := 0
var save_blocked := false
var tool_feedback := ""


func _ready() -> void:
	font = ThemeDB.fallback_font
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var rng := RandomNumberGenerator.new()
	rng.seed = 70841
	for i in range(180):
		stars.append(Vector3(rng.randf_range(0, 960), rng.randf_range(0, 540), rng.randf_range(0.2, 1.0)))
	ship.position = Vector2(80, 150)
	interior.rebuild(ship.modules, false)
	ship_player = interior.spawn_position()
	planet_texture = _make_planet_texture()
	var args := OS.get_cmdline_user_args()
	testing = args.has("--test") or args.has("--no-save")
	if not testing:
		load_game()
	for arg in args:
		if arg.begins_with("--capture="):
			capture_path = arg.trim_prefix("--capture=")
		if arg == "--view=station":
			ship.position = DOCK
			dock_ship()
			ship_player = interior.airlock_position
			board_station()
		if arg == "--view=ship":
			enter_cabin()
		if arg == "--view=yard":
			ship.position = DOCK
			dock_ship()
			mode = "yard"
	queue_redraw()


func _physics_process(dt: float) -> void:
	if paused or help_open:
		return
	simulation_steps += 1
	world.step(dt)
	last_world_acceleration = Vector2.ZERO
	last_angular_acceleration = 0.0
	if not docked and mode in ["flight", "ship"]:
		controls = {"throttle": _key(KEY_W) - _key(KEY_S), "strafe": _key(KEY_E) - _key(KEY_Q), "turn": _key(KEY_D) - _key(KEY_A), "brake": Input.is_physical_key_pressed(KEY_SPACE)} if mode == "flight" else {}
		var previous_position: Vector2 = ship.position
		var previous_angle: float = ship.angle
		var previous_velocity: Vector2 = ship.velocity
		var previous_omega: float = ship.angular_velocity
		ship.step(dt, controls)
		resolve_flight_collisions(previous_position, previous_angle)
		last_world_acceleration = (ship.velocity - previous_velocity) / dt
		last_angular_acceleration = (ship.angular_velocity - previous_omega) / dt
	interior.step(dt, ship.angle, last_world_acceleration, ship.angular_velocity, last_angular_acceleration)
	if mode == "ship":
		_step_ship_player(dt)
	elif mode == "station":
		_step_player(dt)
		if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			var target := Vector2i(((get_global_mouse_position() - ROOM_ORIGIN) / PIXEL).floor())
			use_tool(target, dt)
	queue_redraw()


func _process(dt: float) -> void:
	if not paused:
		elapsed += dt
		toast_time = maxf(0.0, toast_time - dt)
	if mode in ["flight", "ship"]:
		camera = camera.lerp(ship.position + ship.velocity * 0.22, 1.0 - exp(-dt * 4.0))
	queue_redraw()
	if not capture_path.is_empty():
		capture_frame += 1
		if capture_frame == 20:
			if DisplayServer.get_name() == "headless":
				push_error("Rendering capture requires a display; use a virtual display for CI.")
				get_tree().quit(2)
				return
			await RenderingServer.frame_post_draw
			var result := get_viewport().get_texture().get_image().save_png(capture_path)
			print("CAPTURE ", capture_path, " result=", result)
			get_tree().quit(0 if result == OK else 2)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var key: int = event.physical_keycode
		if key == KEY_ESCAPE:
			if help_open:
				help_open = false
			elif mode == "yard":
				mode = yard_return_mode
			else:
				paused = not paused
			return
		if key == KEY_H:
			help_open = not help_open
			return
		if paused:
			if key == KEY_N:
				new_journey()
			return
		if help_open:
			return
		match key:
			KEY_F5:
				save_game()
			KEY_F9:
				_notify("Journey loaded." if load_game() else "No valid save to load.")
			KEY_F:
				interact()
			KEY_B:
				if docked:
					if mode == "yard":
						mode = yard_return_mode
					else:
						yard_return_mode = mode
						mode = "yard"
				else:
					_notify("Dock at Hearth Nine to rebuild your ship.")
			KEY_TAB:
				if mode == "flight":
					enter_cabin()
				elif mode == "ship":
					_notify("Walk to the flight seat and press F to take the helm.")
			KEY_G:
				if mode == "ship":
					interior.gravity_enabled = not interior.gravity_enabled
					_notify("Tank gravity %s. Cabin walking gravity remains on." % ("on" if interior.gravity_enabled else "off"))
					_save_quietly()
			KEY_X:
				if mode == "flight":
					ship.assist = not ship.assist
			KEY_SPACE:
				if mode == "station" and grounded:
					player_velocity.y = -34.0
				elif mode == "ship" and (ship_grounded or interior.is_ladder(ship_player - Vector2(0, 1))):
					ship_player_velocity.y = -30.0
					ship_climbing = false
					ship_jump_cooldown = 0.2
			KEY_1, KEY_2, KEY_3, KEY_4, KEY_5:
				var choice := key - KEY_1
				if mode == "yard":
					selected_kind = BUILD_KINDS[choice]
				elif mode == "station" and choice < 4:
					tool = ["heat", "cool", "patch", "cut"][choice]
	if event is InputEventMouseButton and event.pressed and not paused and not help_open:
		if mode == "yard":
			if event.position.y >= 100 and event.position.y <= 130:
				var choice := int((event.position.x - 60) / 172.0)
				if choice >= 0 and choice < BUILD_KINDS.size():
					selected_kind = BUILD_KINDS[choice]
			elif event.position.y >= 140 and event.position.y <= 410:
				var cell := Vector2i(((event.position - YARD_ORIGIN) / YARD_CELL).round())
				if event.button_index == MOUSE_BUTTON_LEFT:
					build_module(selected_kind, cell)
				elif event.button_index == MOUSE_BUTTON_RIGHT:
					remove_module(cell)
		elif mode == "station" and event.position.y >= 434 and event.position.y <= 470:
			var choice := int((event.position.x - 30) / 112.0)
			if choice >= 0 and choice < 4:
				tool = ["heat", "cool", "patch", "cut"][choice]


func _key(key: Key) -> float:
	return 1.0 if Input.is_physical_key_pressed(key) else 0.0


func _notify(message: String) -> void:
	toast = message
	toast_time = 5.0


func interact() -> bool:
	if mode == "flight":
		return dock_ship()
	if mode == "ship":
		if ship_player.distance_to(interior.cockpit_position) < 2.6:
			if docked:
				return depart()
			mode = "flight"
			_notify("At the helm. TAB returns to your cabin.")
			return true
		if ship_player.distance_to(interior.airlock_position) < 2.6:
			return board_station()
		_notify("F at the flight seat takes the helm. F at the airlock boards a docked station.")
		return false
	if mode == "station":
		if player.x < 15.0:
			return enter_cabin(true)
		if player.distance_to(POWER_SWITCH) < 8.0:
			world.toggle_power()
			_notify("Life support online. Seal the breach and thaw a path." if world.power_on else "Life support switched off.")
			return true
		if player.distance_to(PLANT_CRATE) < 8.0:
			return recover_greenhouse()
		_notify("Move near the power console, seed bank, or left airlock to interact.")
	return false


func enter_cabin(at_airlock: bool = false) -> bool:
	if mode not in ["flight", "station", "ship"]:
		return false
	interior.rebuild(ship.modules, true)
	mode = "ship"
	ship_player = interior.airlock_position if at_airlock else interior.spawn_position()
	ship_player_velocity = Vector2.ZERO
	ship_climbing = false
	_notify("Welcome aboard. A/D walk, W/S climb ladders. F at a seat or airlock.")
	return true


func board_station() -> bool:
	if not docked or mode != "ship":
		_notify("The airlock stays closed until you dock at a station.")
		return false
	if ship_player.distance_to(interior.airlock_position) >= 2.6:
		_notify("Walk to the marked airlock before boarding.")
		return false
	mode = "station"
	player = Vector2(18, 36)
	player_velocity = Vector2.ZERO
	_notify("Hearth Nine. F powers the console. Aim low on the ice to open a passage.")
	_save_quietly()
	return true


func dock_ship() -> bool:
	if ship.position.distance_to(docking_origin()) > 100.0:
		_notify("Fly to the amber docking beacon at Hearth Nine.")
		return false
	if ship.velocity.length() > 35.0 or absf(ship.angular_velocity) > 0.35:
		_notify("Approach slowly. Hold SPACE to brake before docking.")
		return false
	if absf(wrapf(ship.angle, -PI, PI)) > 0.45:
		_notify("Face right to align with the docking collar. Use A / D.")
		return false
	ship.position = docking_origin()
	ship.velocity = Vector2.ZERO
	ship.angular_velocity = 0.0
	ship.angle = 0.0
	docked = true
	mode = "ship"
	interior.rebuild(ship.modules, true)
	ship_player = interior.spawn_position()
	ship_player_velocity = Vector2.ZERO
	_notify("Docked. Walk right to the airlock and press F to board Hearth Nine.")
	_save_quietly()
	return true


func depart() -> bool:
	if not docked:
		return false
	docked = false
	mode = "flight"
	ship.position = docking_origin() - Vector2(35, 0)
	ship.velocity = Vector2(-15, 0)
	ship.angle = 0.0
	ship.angular_velocity = 0.0
	camera = ship.position
	if recovered and _has_module("greenhouse"):
		mission_complete = true
		_notify("A garden aboard your ship. First light, carried home.")
	else:
		_notify("Undocked. Your changes will be here when you return.")
	_save_quietly()
	return true


func recover_greenhouse() -> bool:
	if not docked or player.distance_to(PLANT_CRATE) >= 8.0:
		return false
	if recovered:
		_notify("Seed bank recovered. Open the shipyard with B to fit your greenhouse.")
		return false
	if not world.is_restored():
		_notify("Restore power, seal the hull, and clear a path through the ice first.")
		return false
	recovered = true
	inventory["greenhouse"] += 1
	_notify("Recovered: greenhouse module + living seed bank. Press B to build.")
	_save_quietly()
	return true


func build_module(kind: String, cell: Vector2i) -> bool:
	if not docked or not inventory.has(kind) or int(inventory[kind]) <= 0:
		_notify("No recovered module available. Rescue the seed bank for a greenhouse." if kind == "greenhouse" else "No spare module of that type.")
		return false
	var result: Dictionary = ship.add_module(kind, cell)
	if not result["ok"]:
		_notify(result["reason"])
		return false
	inventory[kind] -= 1
	ship.position = docking_origin()
	interior.rebuild(ship.modules, true)
	ship_player = interior.safe_position(ship_player)
	_notify("Installed %s. Mass, inertia, and power updated." % ShipModel.MODULES[kind]["name"])
	_save_quietly()
	return true


func remove_module(cell: Vector2i) -> bool:
	if not docked:
		return false
	var module: Dictionary = ship.get_module_at(cell)
	if module.is_empty():
		return false
	var kind: String = module["kind"]
	if not inventory.has(kind):
		_notify("Keep the flight deck and reactor attached.")
		return false
	var result: Dictionary = ship.remove_module(cell)
	if not result["ok"]:
		_notify(result["reason"])
		return false
	inventory[kind] += 1
	ship.position = docking_origin()
	interior.rebuild(ship.modules, true)
	ship_player = interior.safe_position(ship_player)
	_notify("Module returned to your spare parts.")
	_save_quietly()
	return true


func _has_module(kind: String) -> bool:
	for module: Dictionary in ship.modules:
		if module["kind"] == kind:
			return true
	return false


func use_tool(cell: Vector2i, dt: float) -> bool:
	if mode != "station" or player.distance_to(Vector2(cell)) > 18.0:
		tool_feedback = "Move closer: tool reach is 18 cells."
		return false
	var result: Dictionary = world.apply_tool(cell, tool, dt)
	tool_feedback = str(result.get("reason", ""))
	return bool(result.get("ok", false))


func _step_player(dt: float) -> void:
	var direction := _key(KEY_D) - _key(KEY_A)
	player_velocity.x = direction * 19.0
	if direction != 0:
		facing = direction
	player_velocity.y = minf(48.0, player_velocity.y + 90.0 * dt)
	_move_player_axis(player_velocity.x * dt, true)
	grounded = false
	_move_player_axis(player_velocity.y * dt, false)


func _step_ship_player(dt: float) -> void:
	ship_jump_cooldown = maxf(0.0, ship_jump_cooldown - dt)
	var direction := _key(KEY_D) - _key(KEY_A)
	var climbing := _key(KEY_S) - _key(KEY_W)
	ship_player_velocity.x = direction * 16.0
	if direction != 0:
		ship_facing = direction
	var ladder: bool = interior.is_ladder(ship_player) or interior.is_ladder(ship_player - Vector2(0, 1))
	if ladder and ship_jump_cooldown <= 0 and (climbing != 0 or (ship_climbing and direction == 0)):
		ship_climbing = true
		ship_player_velocity.y = climbing * 13.0
	else:
		ship_climbing = false
		ship_player_velocity.y = minf(44.0, ship_player_velocity.y + 90.0 * dt)
	_move_ship_axis(ship_player_velocity.x * dt, true)
	ship_grounded = false
	_move_ship_axis(ship_player_velocity.y * dt, false)
	ship_grounded = ship_grounded or interior.has_floor(ship_player)


func _move_ship_axis(distance: float, horizontal: bool) -> void:
	var steps := maxi(1, int(ceil(absf(distance) / 0.18)))
	for i in range(steps):
		var candidate := ship_player + (Vector2(distance / steps, 0) if horizontal else Vector2(0, distance / steps))
		if not interior.can_stand(candidate):
			if not horizontal:
				ship_grounded = distance > 0
				ship_player_velocity.y = 0
			return
		ship_player = candidate


func _move_player_axis(distance: float, horizontal: bool) -> void:
	var steps := maxi(1, int(ceil(absf(distance) / 0.2)))
	for i in range(steps):
		var candidate := player + (Vector2(distance / steps, 0) if horizontal else Vector2(0, distance / steps))
		if _player_blocked(candidate):
			if not horizontal:
				grounded = distance > 0
				player_velocity.y = 0
			return
		player = candidate


func _player_blocked(at: Vector2) -> bool:
	for y in range(int(floor(at.y - 3.5)), int(floor(at.y + 0.1)) + 1):
		for x in range(int(floor(at.x - 1.1)), int(floor(at.x + 1.1)) + 1):
			if x < 9 or x > 88 or y < 7 or y > 39:
				return true
			var material := world.get_cell(x, y)
			if material in [MaterialWorld.MaterialType.METAL, MaterialWorld.MaterialType.GLASS, MaterialWorld.MaterialType.ICE]:
				return true
	return false


func docking_origin(for_ship: Variant = null) -> Vector2:
	var vessel: Variant = ship if for_ship == null else for_ship
	var forward_extent := 20.0
	for module: Dictionary in vessel.modules:
		forward_extent = maxf(forward_extent, float(module["cell"].x) * ShipModel.CELL_SIZE.x + 20.0)
	# The berth holds the forward hull at a stable collar. Adding rooms at the
	# front moves the docked construction origin back to keep them clear.
	return DOCK + Vector2(60.0 - forward_extent, 0.0)


func resolve_flight_collisions(previous_position: Vector2, previous_angle: float) -> void:
	# Every module contributes a conservative swept disc. Straight center
	# sweeps handle fast translation; curved rotation and contact impulses
	# remain simplified and are not a structural-damage solver.
	var hull := Rect2(STATION + Vector2(-200, -75), Vector2(410, 170))
	var earliest := 2.0
	var first_hit: Dictionary = {}
	var chosen_local := Vector2.ZERO
	for module: Dictionary in ship.modules:
		var local: Vector2 = Vector2(module["cell"]) * ShipModel.CELL_SIZE
		var start := previous_position + local.rotated(previous_angle)
		var finish: Vector2 = ship.position + local.rotated(ship.angle)
		var hit: Dictionary = FlightCollision.resolve(start, finish, ship.velocity, ShipModel.CELL_SIZE.length() * 0.5, rocks, hull)
		if hit["hit"] and float(hit["fraction"]) < earliest:
			earliest = float(hit["fraction"])
			first_hit = hit
			chosen_local = local
	if not first_hit.is_empty():
		ship.position = previous_position.lerp(ship.position, earliest)
		ship.angle = lerp_angle(previous_angle, ship.angle, earliest)
		ship.position += first_hit["position"] - (ship.position + chosen_local.rotated(ship.angle))
		ship.velocity = first_hit["velocity"]
		ship.angular_velocity *= 0.3
		_notify("Hull contact. Brake early; your ship carries momentum.")


func snapshot() -> Dictionary:
	return {"schema_version": 2, "ship": ship.to_dict(), "world": world.to_dict(), "interior": interior.to_dict(), "inventory": inventory.duplicate(), "docked": docked, "recovered": recovered, "mission_complete": mission_complete, "player": [player.x, player.y], "ship_player": [ship_player.x, ship_player.y], "resume_mode": yard_return_mode if mode == "yard" else mode}


func apply_snapshot(data: Dictionary) -> bool:
	# Godot JSON numbers decode as floats. Array.has/in is type-sensitive,
	# so validate the numeric version explicitly before accepting either schema.
	var version: Variant = data.get("schema_version")
	if not (version is int or version is float) or not is_finite(float(version)) or (version != 1 and version != 2):
		return false
	if not data.get("ship") is Dictionary or not data.get("world") is Dictionary or not data.get("inventory") is Dictionary:
		return false
	for key in ["docked", "recovered", "mission_complete"]:
		if not data.get(key) is bool:
			return false
	var next_inventory: Dictionary = data["inventory"].duplicate()
	if next_inventory.size() != BUILD_KINDS.size() or (data["mission_complete"] and not data["recovered"]):
		return false
	for kind in BUILD_KINDS:
		var count: Variant = next_inventory.get(kind)
		if not (count is int or count is float) or not is_finite(float(count)) or float(count) != floorf(float(count)) or count < 0 or count > 99:
			return false
		if kind == "greenhouse" and count > 0 and not data["recovered"]:
			return false
		next_inventory[kind] = int(count)
	var next_player: Variant = data.get("player")
	if not next_player is Array or next_player.size() != 2:
		return false
	for value: Variant in next_player:
		if not (value is float or value is int) or not is_finite(float(value)):
			return false
	if next_player[0] < 9 or next_player[0] > 88 or next_player[1] < 7 or next_player[1] > 40:
		return false
	var next_ship = ShipModel.new()
	var next_world = MaterialWorld.new()
	if not next_ship.from_dict(data["ship"]) or not next_world.from_dict(data["world"]):
		return false
	# Recovery, installed modules, and spare parts form a single ledger. A save
	# cannot invent a reward or duplicate it between the ship and the hold.
	var totals := next_inventory.duplicate()
	for module: Dictionary in next_ship.modules:
		if totals.has(module["kind"]):
			totals[module["kind"]] += 1
	var expected := {"habitat": 2, "cargo": 2, "engine": 2, "radiator": 1, "greenhouse": 1 if data["recovered"] else 0}
	for kind in BUILD_KINDS:
		if totals[kind] != expected[kind]:
			return false
	if data["docked"] and (next_ship.position.distance_to(docking_origin(next_ship)) > 0.01 or next_ship.velocity.length() > 0.01 or absf(next_ship.angle) > 0.01 or absf(next_ship.angular_velocity) > 0.01):
		return false
	var next_interior = ShipInterior.new()
	var next_ship_player := Vector2.ZERO
	var next_mode := "station" if data["docked"] else "flight"
	if data["schema_version"] == 2:
		if not data.get("interior") is Dictionary or not next_interior.from_dict(data["interior"], next_ship.modules):
			return false
		var at: Variant = data.get("ship_player")
		if not at is Array or at.size() != 2:
			return false
		for coordinate: Variant in at:
			if not (coordinate is int or coordinate is float) or not is_finite(float(coordinate)):
				return false
		next_ship_player = Vector2(float(at[0]), float(at[1]))
		if not next_interior.can_stand(next_ship_player):
			return false
		if data.get("resume_mode") not in ["flight", "ship", "station"]:
			return false
		next_mode = data["resume_mode"]
		if (next_mode == "station" and not data["docked"]) or (next_mode == "flight" and data["docked"]):
			return false
	else:
		# Version 1 had no walking interior. Derive it without changing saved
		# ship, station, inventory, or the existing boarding presentation.
		next_interior.rebuild(next_ship.modules, false)
		next_ship_player = next_interior.spawn_position()
	ship = next_ship
	world = next_world
	interior = next_interior
	ship_player = next_ship_player
	ship_player_velocity = Vector2.ZERO
	ship_climbing = false
	inventory = next_inventory
	docked = data["docked"]
	recovered = data["recovered"]
	mission_complete = data["mission_complete"]
	player = Vector2(float(next_player[0]), float(next_player[1]))
	player_velocity = Vector2.ZERO
	mode = next_mode
	camera = ship.position
	return true


func save_game(path: String = SAVE_PATH, announce: bool = true) -> bool:
	if save_blocked and path == SAVE_PATH:
		if announce:
			_notify("Unreadable save preserved. Start a New Journey from pause to replace it.")
		return false
	var temporary := path + ".tmp"
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		_notify("Save failed. Current journey remains in memory.")
		return false
	file.store_string(JSON.stringify(snapshot()))
	file.close()
	if FileAccess.file_exists(path):
		DirAccess.copy_absolute(ProjectSettings.globalize_path(path), ProjectSettings.globalize_path(path + ".bak"))
	var result := DirAccess.rename_absolute(ProjectSettings.globalize_path(temporary), ProjectSettings.globalize_path(path))
	if result != OK:
		_notify("Save failed. Previous save retained.")
		return false
	if announce:
		_notify("Journey saved.")
	return true


func load_game(path: String = SAVE_PATH) -> bool:
	if not FileAccess.file_exists(path):
		return false
	var parser := JSON.new()
	var parse_result := parser.parse(FileAccess.get_file_as_string(path))
	var data: Variant = parser.data
	if parse_result != OK or not data is Dictionary or not apply_snapshot(data):
		if path == SAVE_PATH:
			save_blocked = true
		_notify("Save could not be read. Your existing save has not been changed.")
		return false
	if path == SAVE_PATH:
		save_blocked = false
	return true


func _save_quietly() -> void:
	if not testing:
		save_game(SAVE_PATH, false)


func new_journey() -> void:
	save_blocked = false
	ship = ShipModel.new()
	world = MaterialWorld.new()
	interior = ShipInterior.new()
	interior.rebuild(ship.modules, false)
	ship_player = interior.spawn_position()
	ship_player_velocity = Vector2.ZERO
	ship_climbing = false
	ship.position = Vector2(80, 150)
	inventory = {"habitat": 1, "cargo": 2, "engine": 1, "radiator": 1, "greenhouse": 0}
	recovered = false
	mission_complete = false
	docked = false
	paused = false
	mode = "flight"
	player = Vector2(18, 36)
	camera = ship.position
	_notify("A new journey. Hearth Nine is waiting.")


func _draw() -> void:
	if font == null:
		return
	_draw_background()
	if mode == "flight":
		_draw_flight()
	elif mode == "ship" or (mode == "yard" and yard_return_mode == "ship"):
		_draw_ship_interior()
	else:
		_draw_station()
	_draw_hud()
	if mode == "yard":
		_draw_yard()
	if toast_time > 0:
		draw_rect(Rect2(24, 476, 912, 28), Color(0.055, 0.05, 0.085, 0.97))
		_text(Vector2(38, 494), toast, 13, AMBER)
	if help_open or paused:
		_draw_help()


func _draw_background() -> void:
	draw_rect(Rect2(Vector2.ZERO, SIZE), INK)
	var planet_center := Vector2(120, 90) - camera * 0.018
	for radius in range(202, 180, -2):
		draw_circle(planet_center, float(radius), Color(0.37, 0.19, 0.29, 0.035))
	if planet_texture != null:
		draw_texture_rect(planet_texture, Rect2(planet_center - Vector2(180, 180), Vector2(360, 360)), false)
	for star: Vector3 in stars:
		var pos := Vector2(fposmod(star.x - camera.x * star.z * 0.05, 960), fposmod(star.y - camera.y * star.z * 0.05, 540))
		var color := CREAM
		color.a = star.z * 0.65
		draw_rect(Rect2(pos.round(), Vector2.ONE * (2 if star.z > 0.85 else 1)), color)
		if star.z > 0.985:
			draw_line(pos - Vector2(3, 0), pos + Vector2(3, 0), Color(0.8, 0.7, 0.7, 0.28))
			draw_line(pos - Vector2(0, 3), pos + Vector2(0, 3), Color(0.8, 0.7, 0.7, 0.28))


func _make_planet_texture() -> Texture2D:
	# Original procedural pixel surface, cached once. This is game rendering,
	# not a concept image substituted for an executable screenshot.
	var surface := Image.create(240, 240, false, Image.FORMAT_RGBA8)
	var palette := [Color("1e1729"), Color("342338"), Color("513044"), Color("754151"), Color("99545e"), Color("bd756d"), Color("d7937d")]
	for y in range(240):
		for x in range(240):
			var normal := Vector2(float(x - 120), float(y - 120)) / 120.0
			if normal.length_squared() > 1.0:
				continue
			var z := sqrt(1.0 - normal.length_squared())
			var light := clampf(Vector3(normal.x, normal.y, z).dot(Vector3(-0.6, -0.4, 0.7).normalized()), 0.0, 1.0)
			var pattern := sin(x * 0.094 + sin(y * 0.077) * 2.1) * 0.4 + sin(y * 0.061 + x * 0.016) * 0.25
			var grain := float(posmod(x * 37 + y * 73 + x * y * 3, 17)) / 17.0 - 0.5
			var shade := clampi(int(light * 4.5 + pattern + grain * 0.65), 0, 6)
			surface.set_pixel(x, y, palette[shade])
	return ImageTexture.create_from_image(surface)


func _ship_view() -> Dictionary:
	var bounds: Rect2 = interior.scene_bounds
	var zoom := minf(12.0, minf(760.0 / (bounds.size.x + 4), 240.0 / (bounds.size.y + 4)))
	return {"zoom": zoom, "origin": Vector2(480, 274) - bounds.get_center() * zoom}


func _draw_ship_interior() -> void:
	var view := _ship_view()
	var zoom: float = view["zoom"]
	var origin: Vector2 = view["origin"]
	_text(Vector2(30, 135), "ABOARD YOUR SHIP  /  %s" % ("DOCKED AT HEARTH NINE" if docked else "UNDER WAY"), 13, AMBER)
	var current_room: Dictionary = ship.get_module_at(interior.module_cell_at(ship_player - Vector2(0, 1)))
	if not current_room.is_empty():
		_text(Vector2(746, 135), ShipModel.MODULES[current_room["kind"]]["name"].to_upper(), 10, TEAL)
	draw_set_transform(origin, 0, Vector2.ONE * zoom)
	for room: Dictionary in interior.rooms:
		var rect: Rect2 = room["rect"]
		var color: Color = ShipModel.MODULES[room["kind"]]["color"]
		draw_rect(rect.grow(0.25), Color("292230"))
		draw_rect(rect.grow(-0.7), Color("322a2b") if room["kind"] in ["habitat", "cockpit", "greenhouse"] else Color("272931"))
		for n in range(1, 9):
			draw_line(rect.position + Vector2(1, n), rect.position + Vector2(11, n), Color("393238"), 0.08)
		draw_rect(Rect2(rect.position + Vector2(1.5, 1.2), Vector2(9, 0.3)), Color("987b5d"))
		draw_rect(Rect2(rect.position + Vector2(3.4, 1.3), Vector2(3.0, 0.18)), AMBER)
		var p := rect.position
		match room["kind"]:
			"cockpit":
				draw_rect(Rect2(p + Vector2(1.4, 3.3), Vector2(3.4, 1.8)), Color("264146"))
				draw_line(p + Vector2(1.8, 4.5), p + Vector2(4.2, 3.8), TEAL, 0.16)
				draw_rect(Rect2(p + Vector2(2.3, 7.1), Vector2(1.7, 1.6)), Color("ac7656"))
				draw_rect(Rect2(p + Vector2(2.2, 5.8), Vector2(0.5, 2.3)), Color("bd9068"))
				draw_rect(Rect2(p + Vector2(8.0, 4.7), Vector2(2.2, 4.1)), Color("39494b"))
				draw_rect(Rect2(p + Vector2(8.3, 5.1), Vector2(1.6, 2.5)), Color("668b85"), false, 0.13)
				draw_rect(Rect2(p + Vector2(9.0, 6.1), Vector2(0.2, 1.3)), AMBER)
			"habitat":
				draw_rect(Rect2(p + Vector2(1.3, 7.2), Vector2(3.4, 1.5)), Color("936951"))
				draw_rect(Rect2(p + Vector2(1.5, 7.0), Vector2(2.7, 0.7)), Color("c09b77"))
				draw_rect(Rect2(p + Vector2(8.4, 6.7), Vector2(2, 0.4)), Color("b3946e"))
				draw_line(p + Vector2(9.4, 7.1), p + Vector2(9.4, 8.9), color, 0.2)
				draw_rect(Rect2(p + Vector2(9, 6.1), Vector2(0.4, 0.6)), CREAM)
			"greenhouse":
				for n in range(3):
					var stem := p + Vector2(2.6 + n * 3, 8.3)
					draw_rect(Rect2(stem - Vector2(0.7, 0), Vector2(1.4, 0.6)), Color("956e56"))
					draw_line(stem, stem - Vector2(0, 2.6), Color("74a178"), 0.17)
					for leaf in range(3):
						draw_line(stem - Vector2(0, 0.6 + leaf * 0.55), stem + Vector2(0.8 if leaf % 2 else -0.8, -1.1 - leaf * 0.55), TEAL, 0.24)
			"reactor":
				for n in range(3):
					draw_rect(Rect2(p + Vector2(3 + n * 2, 3.0), Vector2(1.5, 4.6)), Color("78523c"))
					draw_rect(Rect2(p + Vector2(3.4 + n * 2, 3.4), Vector2(0.6, 3.6)), AMBER)
				draw_line(p + Vector2(2, 8), p + Vector2(10, 8), Color("a77b56"), 0.4)
			"engine":
				for n in range(3):
					draw_rect(Rect2(p + Vector2(2.0, 3.3 + n * 1.4), Vector2(7.5, 0.7)), color.darkened(0.25))
				draw_rect(Rect2(p + Vector2(8.5, 3), Vector2(1.5, 4.5)), Color("a28d72"))
			"cargo":
				for n in range(3):
					draw_rect(Rect2(p + Vector2(1.5 + n * 3.0, 7.0), Vector2(2.2, 1.8)), Color("987d65"))
					draw_rect(Rect2(p + Vector2(1.7 + n * 3.0, 7.2), Vector2(1.8, 1.4)), Color("b09b7c"), false, 0.12)
			"radiator":
				for n in range(7):
					draw_rect(Rect2(p + Vector2(2.2 + n, 2.5), Vector2(0.4, 5.8)), Color("82869e"))
		for y in range(int(rect.position.y), int(rect.end.y)):
			for x in range(int(rect.position.x), int(rect.end.x)):
				var tile: int = interior.get_cell(x, y)
				if tile == ShipInterior.HULL:
					draw_rect(Rect2(x, y, 1, 1), color.darkened(0.16))
					draw_rect(Rect2(x + 0.08, y + 0.1, 0.8, 0.18), color.lightened(0.18))
					if (x + y) % 3 == 0:
						draw_rect(Rect2(x + 0.3, y + 0.5, 0.14, 0.14), Color("483b35"))
		if room["ladder"]:
			var x := p.x + 6.0
			draw_line(Vector2(x - 0.8, p.y), Vector2(x - 0.8, p.y + 10), Color("b59a6f"), 0.13)
			draw_line(Vector2(x + 0.8, p.y), Vector2(x + 0.8, p.y + 10), Color("b59a6f"), 0.13)
			for y in range(10):
				draw_line(Vector2(x - 0.8, p.y + y + 0.5), Vector2(x + 0.8, p.y + y + 0.5), Color("b59a6f"), 0.12)
	for tank: Dictionary in interior.tanks:
		var bounds: Rect2 = tank["bounds"]
		draw_rect(bounds, Color("203b43"))
		draw_rect(bounds, Color("72978f"), false, 0.12)
		for droplet: Vector2 in tank["positions"]:
			draw_rect(Rect2(droplet - Vector2.ONE * 0.22, Vector2.ONE * 0.44), Color("79c8ca"))
		draw_line(bounds.position + Vector2(0.25, 0.25), bounds.position + Vector2(bounds.size.x * 0.4, 0.25), Color("94c7bd"), 0.12)
	var at := ship_player
	draw_rect(Rect2(at + Vector2(-0.85, -2.8), Vector2(1.7, 2.0)), Color("c4b49a"))
	draw_rect(Rect2(at + Vector2(-0.9, -3.6), Vector2(1.8, 1.3)), CREAM)
	draw_rect(Rect2(at + Vector2(-0.2 if ship_facing > 0 else -0.7, -3.3), Vector2(1.0, 0.65)), AMBER)
	draw_rect(Rect2(at + Vector2(-0.8, -0.8), Vector2(0.6, 0.8)), Color("8f857c"))
	draw_rect(Rect2(at + Vector2(0.2, -0.8), Vector2(0.6, 0.8)), Color("8f857c"))
	draw_set_transform(Vector2.ZERO)
	for room: Dictionary in interior.rooms:
		# Labels above exposed roofs stay clear of a room fitted upstairs.
		# The current room's full name also appears in the cabin status bar.
		if not ship.get_module_at(room["cell"] + Vector2i.UP).is_empty():
			continue
		var p: Vector2 = origin + room["rect"].position * zoom
		var label: String = ShipModel.MODULES[room["kind"]]["name"]
		if zoom < 8:
			label = str(room["kind"]).left(3).to_upper()
		_text(p + Vector2(10, -7), label.to_upper(), 10, MUTED)
	var airlock_label: Vector2 = origin + (interior.airlock_position - Vector2(0, 4.7)) * zoom
	_text(airlock_label - Vector2(20, 0), "AIRLOCK", 9, TEAL)
	var action := "A/D walk · W/S climb ladders between connected floors"
	if ship_player.distance_to(interior.cockpit_position) < 2.6:
		action = "F  UNDOCK AND TAKE THE HELM" if docked else "F  TAKE THE HELM"
	elif ship_player.distance_to(interior.airlock_position) < 2.6:
		action = "F  BOARD HEARTH NINE" if docked else "AIRLOCK SECURED DURING FLIGHT"
	_text(Vector2(30, 417), action, 14, AMBER)
	_text(Vector2(30, 443), "G  Tank gravity: %s  ·  %d contained droplets  ·  Ship speed %.1f" % ["ON" if interior.gravity_enabled else "OFF", interior.water_count(), ship.velocity.length()], 12, TEAL)
	_text(Vector2(30, 462), "Your layout defines these rooms. Onboard tanks respond to the vessel's acceleration and turns.", 12, MUTED)


func _draw_flight() -> void:
	var offset := SIZE * 0.5 - camera
	draw_set_transform(offset)
	for rock: Vector3 in rocks:
		var points := PackedVector2Array()
		for i in range(14):
			var a := float(i) / 14.0 * TAU
			points.append(Vector2(rock.x, rock.y) + Vector2.from_angle(a) * rock.z * (0.85 + 0.12 * sin(i * 7.2)))
		draw_colored_polygon(points, Color("3a3445"))
		draw_polyline(points, Color("73616a"), 2)
		for i in range(8):
			draw_rect(Rect2(Vector2(rock.x + sin(i * 4.0) * rock.z * 0.5, rock.y + cos(i * 7.0) * rock.z * 0.5), Vector2(6, 3)), Color("514553"))
	_draw_station_exterior(STATION)
	draw_arc(DOCK, 48, -1.2, 1.2, 16, AMBER, 2)
	draw_line(DOCK + Vector2(-15, 0), DOCK + Vector2(15, 0), AMBER)
	draw_line(DOCK + Vector2(0, -15), DOCK + Vector2(0, 15), AMBER)
	_text(DOCK + Vector2(-40, 70), "HEARTH NINE", 12, AMBER)
	_draw_ship(ship.position + offset, ship.angle, 1.0, float(controls.get("throttle", 0)))
	draw_set_transform(Vector2.ZERO)
	var toward: Vector2 = DOCK - ship.position
	var marker: Vector2 = SIZE * 0.5 + toward.limit_length(185)
	if toward.length() > 250:
		draw_arc(marker, 8, 0, TAU, 12, AMBER, 1)
		draw_line(marker - toward.normalized() * 15, marker + toward.normalized() * 15, AMBER, 1)
	_draw_flight_panel()


func _draw_station_exterior(center: Vector2) -> void:
	draw_rect(Rect2(center + Vector2(-200, -75), Vector2(410, 170)), Color("242b34"))
	draw_rect(Rect2(center + Vector2(-190, -64), Vector2(390, 115)), Color("304144"))
	for x in range(-180, 210, 40):
		draw_line(center + Vector2(x, -75), center + Vector2(x, 94), Color("937e69"), 4)
		draw_rect(Rect2(center + Vector2(x + 5, -55), Vector2(23, 4)), AMBER if world.power_on else MUTED)
		draw_line(center + Vector2(x + 15, 50), center + Vector2(x + 20, -10), Color("4d7561"), 3)
	draw_rect(Rect2(center + Vector2(-205, 55), Vector2(420, 16)), Color("a68c75"))
	draw_rect(Rect2(center + Vector2(-280, 63), Vector2(80, 12)), Color("876954"))
	draw_rect(Rect2(center + Vector2(-180, 82), Vector2(370, 13)), Color("5a4a48"))
	for i in range(4):
		draw_rect(Rect2(center + Vector2(-150 + i * 90, 95), Vector2(42, 28)), Color("393947"))


func _draw_ship(at: Vector2, rotation_angle: float, zoom: float, throttle: float = 0.0) -> void:
	draw_set_transform(at, rotation_angle, Vector2.ONE * zoom)
	for module: Dictionary in ship.modules:
		var kind: String = module["kind"]
		var center: Vector2 = Vector2(module["cell"]) * ShipModel.CELL_SIZE
		var spec: Dictionary = ShipModel.MODULES[kind]
		var color: Color = spec["color"]
		var hull := PackedVector2Array([center + Vector2(-20, -9), center + Vector2(-15, -14), center + Vector2(15, -14), center + Vector2(20, -9), center + Vector2(20, 10), center + Vector2(15, 14), center + Vector2(-15, 14), center + Vector2(-20, 10)])
		draw_colored_polygon(hull, Color("6b5b56"))
		draw_rect(Rect2(center - Vector2(18, 12), Vector2(36, 24)), color)
		draw_rect(Rect2(center - Vector2(15, 9), Vector2(30, 18)), Color("25272c"))
		draw_rect(Rect2(center + Vector2(-18, 10), Vector2(36, 2)), Color("e4c69f"))
		draw_line(center + Vector2(-14, -13), center + Vector2(14, -13), Color("d9c5a7"), 1)
		for x in [-16, 15]:
			for y in [-10, 10]:
				draw_rect(Rect2(center + Vector2(x, y), Vector2.ONE), Color("4b4647"))
		if ship.get_module_at(module["cell"] + Vector2i.DOWN).is_empty():
			draw_rect(Rect2(center + Vector2(-10, 13), Vector2(20, 3)), Color("655347"))
		if ship.get_module_at(module["cell"] + Vector2i.RIGHT).is_empty() and kind == "cockpit":
			draw_colored_polygon(PackedVector2Array([center + Vector2(14, -9), center + Vector2(21, -5), center + Vector2(21, 5), center + Vector2(14, 8)]), Color("7da6a5"))
		match kind:
			"cockpit":
				draw_rect(Rect2(center + Vector2(7, -8), Vector2(8, 9)), Color("72b3b0"))
				draw_rect(Rect2(center + Vector2(-4, 0), Vector2(7, 8)), Color("bc805a"))
				draw_rect(Rect2(center + Vector2(-14, -6), Vector2(3, 3)), AMBER)
			"reactor":
				draw_rect(Rect2(center + Vector2(-6, -8), Vector2(12, 15)), Color("765344"))
				draw_rect(Rect2(center + Vector2(-3, -6), Vector2(6, 11)), AMBER)
			"engine":
				draw_rect(Rect2(center + Vector2(-24, -8), Vector2(13, 16)), Color("8d969b"))
				if throttle > 0:
					var plume := 14.0 + 7.0 * sin(elapsed * 45.0)
					draw_rect(Rect2(center + Vector2(-24 - plume, -4), Vector2(plume, 8)), Color("bd786b"))
					draw_rect(Rect2(center + Vector2(-34, -2), Vector2(10, 4)), CREAM)
			"habitat":
				draw_rect(Rect2(center + Vector2(-12, 3), Vector2(15, 5)), Color("bd7859"))
				draw_rect(Rect2(center + Vector2(9, 1), Vector2(3, 6)), Color("777d56"))
				draw_rect(Rect2(center + Vector2(-3, -8), Vector2(5, 2)), AMBER)
			"greenhouse":
				for x in [-9, 0, 9]:
					draw_line(center + Vector2(x, 8), center + Vector2(x, -6), TEAL, 1)
					draw_rect(Rect2(center + Vector2(x - 3, -4), Vector2(6, 3)), Color("80b774"))
			"radiator":
				for x in range(-12, 14, 4):
					draw_line(center + Vector2(x, -7), center + Vector2(x, 7), color, 2)
			"cargo":
				draw_rect(Rect2(center + Vector2(-11, -5), Vector2(10, 12)), Color("9a8172"))
				draw_rect(Rect2(center + Vector2(3, 0), Vector2(9, 7)), Color("aa9b7a"))
	draw_set_transform(Vector2.ZERO)


func _draw_station() -> void:
	_draw_ship(Vector2(215, 346), 0.0, 1.6)
	draw_rect(Rect2(315, 350, 135, 10), Color("8f7962"))
	draw_line(Vector2(318, 327), Vector2(443, 327), Color("c29a70"), 2)
	for x in range(322, 443, 25):
		draw_line(Vector2(x, 327), Vector2(x, 350), Color("8f7962"), 2)
	_text(Vector2(120, 390), "YOUR SHIP", 11, MUTED)
	var room := Rect2(ROOM_ORIGIN + Vector2(8, 6) * PIXEL, Vector2(82, 35) * PIXEL)
	draw_rect(room, Color("1c292b") if world.power_on else Color("20202c"))
	for x in range(10, 89, 12):
		draw_line(ROOM_ORIGIN + Vector2(x, 7) * PIXEL, ROOM_ORIGIN + Vector2(x, 40) * PIXEL, Color("3c4746"), 3)
		if world.power_on:
			draw_rect(Rect2(ROOM_ORIGIN + Vector2(x + 1, 9) * PIXEL, Vector2(26, 3)), AMBER)
			var lamp := ROOM_ORIGIN + Vector2(x + 3.5, 10) * PIXEL
			draw_colored_polygon(PackedVector2Array([lamp - Vector2(7, 0), lamp + Vector2(7, 0), lamp + Vector2(24, 110), lamp + Vector2(-24, 110)]), Color(0.8, 0.62, 0.36, 0.055))
		for y in [16, 28]:
			draw_rect(Rect2(ROOM_ORIGIN + Vector2(x + 2, y) * PIXEL, Vector2(30, 2)), Color("39413f"))
	# Pipes, hanging cable, and the service deck sit behind the material field.
	var pipe_points := PackedVector2Array([ROOM_ORIGIN + Vector2(22, 35) * PIXEL, ROOM_ORIGIN + Vector2(22, 19) * PIXEL, ROOM_ORIGIN + Vector2(83, 19) * PIXEL, ROOM_ORIGIN + Vector2(83, 29) * PIXEL])
	draw_polyline(pipe_points, Color("4b3f35"), 7)
	draw_polyline(pipe_points, Color("8c7050"), 3)
	for x in range(10, 89, 8):
		var at := ROOM_ORIGIN + Vector2(x, 42) * PIXEL
		draw_rect(Rect2(at, Vector2(34, 9)), Color("3e3438"))
		draw_line(at + Vector2(3, 0), at + Vector2(25, 12), Color("79614c"), 2)
	for x in range(55, 86, 6):
		var root_at := ROOM_ORIGIN + Vector2(x, 39) * PIXEL
		var height := 35 + posmod(x * 17, 58)
		var green := Color("628c68") if world.power_on else Color("394e4d")
		draw_line(root_at, root_at - Vector2(3, height), green, 2)
		for n in range(5):
			var leaf := root_at - Vector2(2, n * height / 6)
			draw_line(leaf, leaf + Vector2(9 if n % 2 == 0 else -10, -9), green, 3)
			draw_rect(Rect2(leaf + Vector2(7 if n % 2 == 0 else -12, -10), Vector2(6, 3)), green.lightened(0.15))
		draw_rect(Rect2(root_at - Vector2(8, 1), Vector2(16, 5)), Color("8e6951"))
	# Simulation cells are rendered directly; the decorations above carry no mass.
	for y in range(MaterialWorld.H):
		for x in range(MaterialWorld.W):
			var material: int = world.get_cell(x, y)
			if material == MaterialWorld.MaterialType.EMPTY:
				continue
			var color := Color("7b6d60")
			match material:
				MaterialWorld.MaterialType.GLASS:
					color = Color("6e9493")
				MaterialWorld.MaterialType.WATER:
					color = Color("69b8c2")
				MaterialWorld.MaterialType.ICE:
					color = Color("b1d9d7")
				MaterialWorld.MaterialType.METAL:
					color = Color("8a7766") if (x + y) % 3 == 0 else Color("645952")
			var temperature: float = world.temperatures[world.index(x, y)]
			if temperature > 70:
				color = color.lerp(Color("ec9362"), clampf((temperature - 70) / 150, 0, 0.8))
			draw_rect(Rect2(ROOM_ORIGIN + Vector2(x, y) * PIXEL, Vector2.ONE * PIXEL), color)
	var console_at := ROOM_ORIGIN + POWER_SWITCH * PIXEL
	draw_rect(Rect2(console_at - Vector2(11, 16), Vector2(22, 16)), Color("967a5e"))
	draw_rect(Rect2(console_at - Vector2(8, 13), Vector2(16, 7)), TEAL if world.power_on else ROSE)
	_text(console_at + Vector2(-23, 24), "F  POWER", 10, CREAM)
	var crate_at := ROOM_ORIGIN + PLANT_CRATE * PIXEL
	draw_rect(Rect2(crate_at - Vector2(10, 12), Vector2(20, 13)), Color("799275"))
	_text(crate_at + Vector2(-27, 24), "RECOVERED" if recovered else "F  SEEDS", 10, TEAL if recovered else CREAM)
	var suit := ROOM_ORIGIN + player * PIXEL
	draw_line(Vector2(439, 330), suit - Vector2(3, 10), Color("8c7967"), 1)
	draw_rect(Rect2(suit - Vector2(7, 16), Vector2(12, 13)), Color("c5b497"))
	draw_rect(Rect2(suit - Vector2(6, 22), Vector2(12, 9)), CREAM)
	draw_rect(Rect2(suit + Vector2(-2 if facing > 0 else -5, -20), Vector2(7, 5)), AMBER)
	draw_rect(Rect2(suit - Vector2(6, 4), Vector2(4, 4)), Color("998c7c"))
	draw_rect(Rect2(suit - Vector2(0, 4), Vector2(4, 4)), Color("998c7c"))
	var mouse := get_global_mouse_position()
	var target := (mouse - ROOM_ORIGIN) / PIXEL
	if mode == "station" and Rect2(ROOM_ORIGIN, Vector2(MaterialWorld.W, MaterialWorld.H) * PIXEL).has_point(mouse):
		var in_reach := player.distance_to(target) <= 18.0
		var color := (AMBER if tool == "heat" else TEAL) if in_reach else ROSE
		draw_rect(Rect2(ROOM_ORIGIN + target.floor() * PIXEL, Vector2.ONE * PIXEL), color, false, 1)
		if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and in_reach:
			draw_line(suit - Vector2(0, 10), mouse, color, 2)
	var state: Dictionary = world.status()
	# A depressurized room has no escaping-air trail. Keep the original
	# repair target readable even after the finite air supply has escaped.
	var original_breach_open := false
	for y in range(23, 27):
		if world.get_cell(MaterialWorld.RIGHT, y) in [MaterialWorld.EMPTY, MaterialWorld.WATER]:
			original_breach_open = true
	if original_breach_open:
		var breach_at := ROOM_ORIGIN + Vector2(MaterialWorld.RIGHT + 0.5, 25) * PIXEL
		draw_rect(Rect2(breach_at - Vector2(7, 13), Vector2(14, 24)), ROSE, false, 1)
		draw_line(breach_at + Vector2(7, -8), breach_at + Vector2(15, -18), ROSE, 1)
		_text(breach_at + Vector2(17, -19), "BREACH", 10, ROSE)
		_text(breach_at + Vector2(17, -6), "3  PATCH", 9, MUTED)
	if state.get("breach_cells", 0) > 0 and world.pressure > 0.02:
		for i in range(9):
			var t := fposmod(elapsed * 36 + i * 8, 65)
			draw_line(ROOM_ORIGIN + Vector2(89, 24) * PIXEL + Vector2(t, i - 4), ROOM_ORIGIN + Vector2(89, 24) * PIXEL + Vector2(t + 4, i - 4), Color(0.6, 0.8, 0.8, (1 - t / 65) * world.pressure), 1)
	_text(ROOM_ORIGIN + Vector2(10, -10), "HEARTH NINE / BOTANICAL ARCHIVE", 12, AMBER)
	draw_rect(Rect2(24, 126, 270, 158), Color(0.055, 0.05, 0.085, 0.94))
	_text(Vector2(36, 148), "Pressure  %d%%" % roundi(world.pressure * 100), 14, TEAL if world.pressure >= 0.75 else ROSE)
	_bar(Rect2(36, 158, 180, 5), world.pressure, TEAL)
	_text(Vector2(36, 190), "Tool heat  %d / %d HU" % [world.heat_reservoir, world.total_tool_capacity], 12, CREAM)
	_bar(Rect2(36, 200, 180, 5), world.heat_reservoir / world.total_tool_capacity, AMBER)
	_text(Vector2(36, 230), "F at left airlock: return aboard", 11, MUTED)
	_text(Vector2(36, 248), "B: open shipyard", 11, MUTED)
	_text(Vector2(36, 270), "Hull gaps: %d  ·  3 PATCH repairs" % state.get("breach_cells", 0), 11, ROSE if state.get("breach_cells", 0) > 0 else TEAL)
	for i in range(4):
		var kind: String = ["heat", "cool", "patch", "cut"][i]
		var rect := Rect2(30 + i * 112, 434, 104, 32)
		draw_rect(rect, Color("4b3e37") if tool == kind else Color("23212e"))
		draw_rect(rect, AMBER if tool == kind else Color("59515c"), false, 1)
		_text(rect.position + Vector2(10, 21), "%d  %s" % [i + 1, kind.to_upper()], 12, CREAM)
	_text(Vector2(505, 455), "Hold LMB to use · range 18 cells", 12, MUTED)
	if not tool_feedback.is_empty():
		_text(Vector2(405, 418), tool_feedback, 11, AMBER)


func _draw_hud() -> void:
	draw_rect(Rect2(0, 0, 960, 70), Color(0.05, 0.043, 0.07, 0.93))
	_text(Vector2(28, 36), "S U N W A K E", 24, CREAM)
	_text(Vector2(29, 56), "FIRST LIGHT  /  PROTOTYPE 0.2", 10, MUTED)
	_text(Vector2(722, 29), "H  HELP    ESC  PAUSE", 11, MUTED)
	_text(Vector2(722, 48), "F5  SAVE    F9  LOAD", 11, MUTED)
	var objective := "01  Fly to Hearth Nine. Dock at the amber beacon."
	if docked:
		objective = "02  Power → thaw a passage → seal hull → recover seeds."
	if recovered:
		objective = "03  Greenhouse installed. Return to the flight seat and depart." if _has_module("greenhouse") else "03  Fit the greenhouse in your shipyard. Then depart."
	if mission_complete:
		objective = "FIRST LIGHT COMPLETE  ·  A living garden travels with you."
	_text(Vector2(30, 100), objective, 15, TEAL if mission_complete else CREAM)
	draw_rect(Rect2(0, 510, 960, 30), Color("15131f"))
	var hint := "W/S thrust · A/D turn · Q/E strafe · SPACE brake · X assist · F dock · TAB cabin"
	if mode == "station":
		hint = "A/D walk · SPACE jump · 1–4 tools · Mouse aim/use · F interact · B shipyard"
	elif mode == "ship":
		hint = "A/D walk · W/S ladders · SPACE jump · F seat/airlock · G tank gravity · B shipyard"
	elif mode == "yard":
		hint = "1–5 select module · LMB attach · RMB remove · B or ESC return aboard"
	_text(Vector2(28, 529), hint, 12, MUTED)


func _draw_flight_panel() -> void:
	var stats: Dictionary = ship.properties()
	draw_rect(Rect2(28, 396, 325, 72), Color(0.055, 0.05, 0.085, 0.95))
	_text(Vector2(40, 417), "SPEED %5.1f   MASS %.1f   ASSIST %s" % [ship.velocity.length(), stats["mass"], "ON" if ship.assist else "OFF"], 12, CREAM)
	_text(Vector2(40, 438), "HEARTH NINE  %d m   ·   Dock below 35 m/s" % ship.position.distance_to(docking_origin()), 11, AMBER)
	_text(Vector2(40, 457), "Thrust %.0f   Power margin %+.0f" % [stats["thrust"], stats["power"]], 11, MUTED)
	var box := Rect2(780, 364, 152, 103)
	draw_rect(box, Color(0.055, 0.05, 0.085, 0.95))
	draw_rect(box, Color("4e4558"), false, 1)
	_text(box.position + Vector2(10, 18), "LOCAL SPACE", 10, MUTED)
	var point: Vector2 = box.position + Vector2(30, 60) + (ship.position - Vector2(80, 150)) * 0.085
	point = point.clamp(box.position + Vector2(5, 25), box.end - Vector2(5, 5))
	draw_circle(point, 3, TEAL)
	draw_rect(Rect2(box.position + Vector2(80, 56), Vector2(8, 8)), AMBER)


func _draw_yard() -> void:
	draw_rect(Rect2(18, 73, 924, 399), Color("181620"))
	_text(Vector2(38, 95), "YOUR SHIP  /  DOCKSIDE ASSEMBLY", 15, AMBER)
	for i in range(BUILD_KINDS.size()):
		var kind: String = BUILD_KINDS[i]
		var rect := Rect2(60 + i * 172, 101, 163, 28)
		draw_rect(rect, Color("484238") if kind == selected_kind else Color("292631"))
		_text(rect.position + Vector2(7, 19), "%d %s ×%d" % [i + 1, kind.capitalize(), inventory[kind]], 12, CREAM if inventory[kind] > 0 else MUTED)
	for y in range(-4, 5):
		for x in range(-8, 9):
			var at := YARD_ORIGIN + Vector2(x, y) * YARD_CELL
			draw_rect(Rect2(at - YARD_CELL * 0.5, YARD_CELL), Color("35313e"), false, 1)
	for module: Dictionary in ship.modules:
		var at := YARD_ORIGIN + Vector2(module["cell"]) * YARD_CELL
		var color: Color = ShipModel.MODULES[module["kind"]]["color"]
		draw_rect(Rect2(at - YARD_CELL * 0.5 + Vector2.ONE, YARD_CELL - Vector2(2, 2)), color.darkened(0.4))
		draw_rect(Rect2(at - YARD_CELL * 0.5 + Vector2.ONE, YARD_CELL - Vector2(2, 2)), color, false, 1)
		_text(at + Vector2(-8, 4), str(module["kind"]).left(2).to_upper(), 11, CREAM)
	var mouse := get_global_mouse_position()
	var cell := Vector2i(((mouse - YARD_ORIGIN) / YARD_CELL).round())
	var valid: Dictionary = ship.can_add(selected_kind, cell)
	if abs(cell.x) <= 8 and abs(cell.y) <= 4:
		var at := YARD_ORIGIN + Vector2(cell) * YARD_CELL
		var color := TEAL if valid["ok"] and inventory[selected_kind] > 0 else ROSE
		draw_rect(Rect2(at - YARD_CELL * 0.5, YARD_CELL), color, false, 2)
	var stats: Dictionary = ship.properties()
	var com: Vector2 = stats["com"] / ShipModel.CELL_SIZE * YARD_CELL + YARD_ORIGIN
	draw_line(com - Vector2(4, 0), com + Vector2(4, 0), CREAM, 2)
	draw_line(com - Vector2(0, 4), com + Vector2(0, 4), CREAM, 2)
	_text(Vector2(780, 180), "MASS", 10, MUTED)
	_text(Vector2(780, 202), "%.1f" % stats["mass"], 20, CREAM)
	_text(Vector2(780, 230), "THRUST / MASS", 10, MUTED)
	_text(Vector2(780, 252), "%.1f" % (stats["thrust"] / stats["mass"]), 20, CREAM)
	_text(Vector2(780, 280), "POWER MARGIN", 10, MUTED)
	_text(Vector2(780, 302), "%+.0f" % stats["power"], 20, TEAL if stats["power"] >= 0 else ROSE)
	_text(Vector2(780, 330), "+ center of mass", 10, MUTED)
	var hovered: Dictionary = ship.get_module_at(cell)
	if not hovered.is_empty():
		_text(Vector2(780, 360), ShipModel.MODULES[hovered["kind"]]["name"], 11, CREAM)
	_text(Vector2(38, 425), "Place connected rooms. LMB installs · RMB returns a module · B closes", 13, CREAM)
	_text(Vector2(38, 447), "Added mass changes acceleration. Off-center thrust changes torque. Engines share reactor power.", 12, MUTED)


func _draw_help() -> void:
	draw_rect(Rect2(Vector2.ZERO, SIZE), Color(0.02, 0.015, 0.035, 0.91))
	_text(Vector2(120, 85), "JOURNEY PAUSED" if paused else "A SMALL SHIP. SOMETHING WORTH SAVING.", 22, CREAM)
	var lines := [
		"Fly to the amber beacon. Brake, face right, and press F to dock your ship.",
		"W/S: forward/reverse   A/D: rotate   Q/E: strafe   SPACE: brake",
		"X toggles flight assist. TAB leaves the helm; the ship keeps moving.",
		"Aboard: A/D walk, W/S climb ladders. F at the seat pilots or undocks.",
		"F at your ship's airlock boards a docked station. F at its left exit returns.",
		"Station: A/D walk, SPACE jump. F operates the console or seed bank.",
		"1 heat / 2 cool / 3 patch / 4 cut. Aim with the mouse; hold LMB.",
		"Turn on power. Melt a path through the ice. Patch the right-wall breach.",
		"At 75% pressure with power and a clear ice gate, recover the seed bank.",
		"B opens the shipyard. Select a room, then attach it beside an existing one.",
		"Visit the greenhouse you attached. G toggles the onboard tank's gravity.",
		"F5 saves, F9 loads. Major mission and building actions also save.",
		"H or ESC closes help. ESC pauses. While paused, N starts a new journey."
	]
	for i in range(lines.size()):
		_text(Vector2(120, 125 + i * 25), lines[i], 13, MUTED if i % 2 else CREAM)
	_text(Vector2(120, 471), "EARLY PROTOTYPE: one destination and bounded tank droplets; full moving-grid fluids are future work.", 11, AMBER)


func _text(at: Vector2, text: String, size: int = 14, color: Color = CREAM) -> void:
	draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)


func _bar(rect: Rect2, value: float, color: Color) -> void:
	draw_rect(rect, Color("39313c"))
	draw_rect(Rect2(rect.position, Vector2(rect.size.x * clampf(value, 0, 1), rect.size.y)), color)
