extends Node2D

## SUNWAKE's first complete mission. The flight and station views share saved
## ship/mission state; a moving ship-local material grid is a later milestone.
const ShipModel = preload("res://scripts/ship_model.gd")
const MaterialWorld = preload("res://scripts/material_world.gd")
const FlightCollision = preload("res://scripts/flight_collision.gd")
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
	if mode == "flight":
		controls = {"throttle": _key(KEY_W) - _key(KEY_S), "strafe": _key(KEY_E) - _key(KEY_Q), "turn": _key(KEY_D) - _key(KEY_A), "brake": Input.is_physical_key_pressed(KEY_SPACE)}
		var previous_position: Vector2 = ship.position
		var previous_angle: float = ship.angle
		ship.step(dt, controls)
		resolve_flight_collisions(previous_position, previous_angle)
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
	if mode == "flight":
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
				mode = "station"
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
					mode = "station" if mode == "yard" else "yard"
				else:
					_notify("Dock at Hearth Nine to rebuild your ship.")
			KEY_X:
				if mode == "flight":
					ship.assist = not ship.assist
			KEY_SPACE:
				if mode == "station" and grounded:
					player_velocity.y = -34.0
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
	if mode == "station":
		if player.distance_to(POWER_SWITCH) < 8.0:
			world.toggle_power()
			_notify("Life support online. Seal the breach and thaw a path." if world.power_on else "Life support switched off.")
			return true
		if player.distance_to(PLANT_CRATE) < 8.0:
			return recover_greenhouse()
		if player.x < 19.0:
			return depart()
		_notify("Move near the power console, seed bank, or left airlock to interact.")
	return false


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
	mode = "station"
	player = Vector2(18, 36)
	player_velocity = Vector2.ZERO
	_notify("Docked. F at the power console. 1–4 select tools; hold mouse to use.")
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
	return {"schema_version": 1, "ship": ship.to_dict(), "world": world.to_dict(), "inventory": inventory.duplicate(), "docked": docked, "recovered": recovered, "mission_complete": mission_complete, "player": [player.x, player.y]}


func apply_snapshot(data: Dictionary) -> bool:
	if data.get("schema_version") != 1 or not data.get("ship") is Dictionary or not data.get("world") is Dictionary or not data.get("inventory") is Dictionary:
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
	ship = next_ship
	world = next_world
	inventory = next_inventory
	docked = data["docked"]
	recovered = data["recovered"]
	mission_complete = data["mission_complete"]
	player = Vector2(float(next_player[0]), float(next_player[1]))
	player_velocity = Vector2.ZERO
	mode = "station" if docked else "flight"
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
	draw_circle(planet_center, 180, Color("382234"))
	for y in range(-160, 170, 6):
		var half := sqrt(maxf(0.0, 180.0 * 180.0 - y * y))
		var color := Color("704252") if posmod(y, 18) == 0 else Color("4e2d42")
		draw_line(planet_center + Vector2(-half, y), planet_center + Vector2(half, y), color, 3)
	for star: Vector3 in stars:
		var pos := Vector2(fposmod(star.x - camera.x * star.z * 0.05, 960), fposmod(star.y - camera.y * star.z * 0.05, 540))
		var color := CREAM
		color.a = star.z * 0.65
		draw_rect(Rect2(pos.round(), Vector2.ONE * (2 if star.z > 0.85 else 1)), color)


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
		draw_rect(Rect2(center - Vector2(20, 14), Vector2(40, 28)), Color("6b5b56"))
		draw_rect(Rect2(center - Vector2(18, 12), Vector2(36, 24)), color)
		draw_rect(Rect2(center - Vector2(15, 9), Vector2(30, 18)), Color("25272c"))
		draw_rect(Rect2(center + Vector2(-18, 10), Vector2(36, 2)), Color("e4c69f"))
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
	for x in range(55, 86, 6):
		var root_at := ROOM_ORIGIN + Vector2(x, 39) * PIXEL
		var height := 35 + posmod(x * 17, 58)
		var green := Color("628c68") if world.power_on else Color("394e4d")
		draw_line(root_at, root_at - Vector2(3, height), green, 2)
		for n in range(5):
			var leaf := root_at - Vector2(2, n * height / 6)
			draw_line(leaf, leaf + Vector2(9 if n % 2 == 0 else -10, -9), green, 3)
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
	if state.get("breach_cells", 0) > 0 and world.pressure > 0.02:
		for i in range(9):
			var t := fposmod(elapsed * 36 + i * 8, 65)
			draw_line(ROOM_ORIGIN + Vector2(89, 24) * PIXEL + Vector2(t, i - 4), ROOM_ORIGIN + Vector2(89, 24) * PIXEL + Vector2(t + 4, i - 4), Color(0.6, 0.8, 0.8, (1 - t / 65) * world.pressure), 1)
	_text(ROOM_ORIGIN + Vector2(10, -10), "HEARTH NINE / BOTANICAL ARCHIVE", 12, AMBER)
	_text(Vector2(36, 148), "Pressure  %d%%" % roundi(world.pressure * 100), 14, TEAL if world.pressure >= 0.75 else ROSE)
	_bar(Rect2(36, 158, 180, 5), world.pressure, TEAL)
	_text(Vector2(36, 190), "Tool heat  %d / %d HU" % [world.heat_reservoir, world.total_tool_capacity], 12, CREAM)
	_bar(Rect2(36, 200, 180, 5), world.heat_reservoir / world.total_tool_capacity, AMBER)
	_text(Vector2(36, 230), "F at left airlock: return to flight", 11, MUTED)
	_text(Vector2(36, 248), "B: open shipyard", 11, MUTED)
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
	_text(Vector2(29, 56), "FIRST LIGHT  /  PROTOTYPE 0.1", 10, MUTED)
	_text(Vector2(722, 29), "H  HELP    ESC  PAUSE", 11, MUTED)
	_text(Vector2(722, 48), "F5  SAVE    F9  LOAD", 11, MUTED)
	var objective := "01  Fly to Hearth Nine. Dock at the amber beacon."
	if docked:
		objective = "02  Power → thaw a passage → seal hull → recover seeds."
	if recovered:
		objective = "03  Fit the greenhouse in your shipyard. Then depart."
	if mission_complete:
		objective = "FIRST LIGHT COMPLETE  ·  A living garden travels with you."
	_text(Vector2(30, 100), objective, 15, TEAL if mission_complete else CREAM)
	draw_rect(Rect2(0, 510, 960, 30), Color("15131f"))
	var hint := "W/S thrust · A/D turn · Q/E strafe · SPACE brake · X flight assist · F dock"
	if mode != "flight":
		hint = "A/D walk · SPACE jump · 1–4 tools · Mouse aim/use · F interact · B shipyard"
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
		_text(at + Vector2(-5, 5), str(module["kind"]).left(1).to_upper(), 13, CREAM)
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
	_text(Vector2(38, 425), "Place connected rooms. LMB installs · RMB returns a module · B closes", 13, CREAM)
	_text(Vector2(38, 447), "Added mass changes acceleration. Off-center thrust changes torque. Engines share reactor power.", 12, MUTED)


func _draw_help() -> void:
	draw_rect(Rect2(Vector2.ZERO, SIZE), Color(0.02, 0.015, 0.035, 0.91))
	_text(Vector2(120, 85), "JOURNEY PAUSED" if paused else "A SMALL SHIP. SOMETHING WORTH SAVING.", 22, CREAM)
	var lines := [
		"Fly to the amber beacon. Brake, face right, and press F to dock.",
		"W/S: forward/reverse   A/D: rotate   Q/E: strafe   SPACE: brake",
		"X toggles flight assist. With assist off, momentum carries you onward.",
		"Inside: A/D walk, SPACE jump. F operates the nearby console or seed bank.",
		"1 heat / 2 cool / 3 patch / 4 cut. Aim with the mouse; hold LMB.",
		"Turn on power. Melt a path through the ice. Patch the right-wall breach.",
		"At 75% pressure with power and a clear ice gate, recover the seed bank.",
		"B opens the shipyard. Select a room, then attach it beside an existing one.",
		"Return to the left airlock and press F. Your new ship is ready to fly.",
		"F5 saves, F9 loads. Major mission and building actions also save.",
		"H or ESC closes help. ESC pauses. While paused, N starts a new journey."
	]
	for i in range(lines.size()):
		_text(Vector2(120, 133 + i * 27), lines[i], 14, MUTED if i % 2 else CREAM)
	_text(Vector2(120, 463), "EARLY PROTOTYPE: one destination, stylized materials, no ship-interior fluid coupling yet.", 11, AMBER)


func _text(at: Vector2, text: String, size: int = 14, color: Color = CREAM) -> void:
	draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)


func _bar(rect: Rect2, value: float, color: Color) -> void:
	draw_rect(rect, Color("39313c"))
	draw_rect(Rect2(rect.position, Vector2(rect.size.x * clampf(value, 0, 1), rect.size.y)), color)
