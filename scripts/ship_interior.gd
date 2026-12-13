extends RefCounted
class_name SunwakeInterior

## Walkable ship rooms derived from the same module grid as flight.
## Coordinates are interior cells, with an astronaut position at its feet.
## Each module owns [cell * (12,10), (cell + 1) * (12,10)). Floor division
## keeps negative module coordinates correct. Room orientation changes ship
## equipment, not the direction of the fictional cabin gravity.
##
## The sealed tank is a deliberately small moving-frame experiment. Equal-mass
## droplets have inelastic contacts; there is no incompressibility, surface
## tension, fluid pressure, thermodynamics, or coupling to walking collision.
## Frame acceleration includes translation, Euler, centrifugal and Coriolis
## terms about the ship's mass centre. Acceleration/speed limits keep this
## bounded game approximation stable; they are not a full rotating-fluid solve.

const ShipModel = preload("res://scripts/ship_model.gd")
const MODULE_SIZE: Vector2i = Vector2i(12, 10)
const ROOM_W: int = 12
const ROOM_H: int = 10
const BODY_WIDTH: float = 2.0
const BODY_HEIGHT: float = 3.5
const WORLD_PER_CELL: Vector2 = Vector2(40.0 / 12.0, 28.0 / 10.0)
enum Tile { VOID, EMPTY, HULL, LADDER }
const VOID: int = Tile.VOID
const EMPTY: int = Tile.EMPTY
const HULL: int = Tile.HULL
const LADDER: int = Tile.LADDER
const SNAPSHOT_VERSION: int = 1
const PARTICLES_PER_TANK: int = 32
const DROPLET_RADIUS: float = 0.22
const CABIN_GRAVITY: float = 22.0
const MAX_TANK_ACCELERATION: float = 180.0
const MAX_DROPLET_SPEED: float = 35.0
const TANK_STEP: float = 1.0 / 120.0
const TANK_KINDS: Array[String] = ["habitat", "cargo", "greenhouse"]

var rooms: Array[Dictionary] = []
var tanks: Array[Dictionary] = []
var scene_bounds: Rect2 = Rect2()
var cockpit_position: Vector2 = Vector2.ZERO
var airlock_position: Vector2 = Vector2.ZERO
var gravity_enabled: bool = true
var tick: int = 0

var _tiles: Dictionary = {}
var _modules: Array[Dictionary] = []
var _room_lookup: Dictionary = {}
var _ship_com: Vector2 = Vector2.ZERO


func module_cell_at(at: Vector2) -> Vector2i:
	return Vector2i(floori(at.x / ROOM_W), floori(at.y / ROOM_H))


func module_origin(cell: Vector2i) -> Vector2i:
	return cell * MODULE_SIZE


func room_rect(cell: Vector2i) -> Rect2:
	return Rect2(Vector2(module_origin(cell)), Vector2(MODULE_SIZE))


func room_at(at: Vector2) -> Dictionary:
	return _room_lookup.get(module_cell_at(at), {}).duplicate(true)


func interior_to_ship(at: Vector2) -> Vector2:
	# Ship module coordinates describe centres; interior coordinates describe
	# each block's upper left corner.
	return (at - Vector2(MODULE_SIZE) * 0.5) * WORLD_PER_CELL


func ship_to_interior(at: Vector2) -> Vector2:
	return at / WORLD_PER_CELL + Vector2(MODULE_SIZE) * 0.5


func interior_to_world(at: Vector2, ship_position: Vector2, ship_angle: float) -> Vector2:
	return ship_position + interior_to_ship(at).rotated(ship_angle)


func world_to_interior(at: Vector2, ship_position: Vector2, ship_angle: float) -> Vector2:
	return ship_to_interior((at - ship_position).rotated(-ship_angle))


func _key(cell: Vector2i) -> String:
	return "%d,%d" % [cell.x, cell.y]


func rebuild(modules: Array, preserve: bool = true) -> bool:
	var candidate: Array[Dictionary] = _validated_modules(modules)
	if candidate.is_empty():
		return false
	var old_tanks: Dictionary = {}
	if preserve:
		for tank in tanks:
			old_tanks[tank["room_key"]] = tank
	var occupied: Dictionary = {}
	for module in candidate:
		occupied[module["cell"]] = module
	var next_tiles: Dictionary = {}
	var next_rooms: Array[Dictionary] = []
	var next_tanks: Array[Dictionary] = []
	var minimum: Vector2i = candidate[0]["cell"]
	var maximum: Vector2i = minimum
	var next_cockpit: Vector2 = Vector2.ZERO
	var next_airlock: Vector2 = Vector2.ZERO
	var weighted_centre: Vector2 = Vector2.ZERO
	var mass: float = 0.0
	for module in candidate:
		var cell: Vector2i = module["cell"]
		var kind: String = module["kind"]
		var origin: Vector2i = module_origin(cell)
		minimum = Vector2i(mini(minimum.x, cell.x), mini(minimum.y, cell.y))
		maximum = Vector2i(maxi(maximum.x, cell.x), maxi(maximum.y, cell.y))
		var doors: Dictionary = {
			"left": occupied.has(cell + Vector2i.LEFT),
			"right": occupied.has(cell + Vector2i.RIGHT),
			"up": occupied.has(cell + Vector2i.UP),
			"down": occupied.has(cell + Vector2i.DOWN)
		}
		for y in range(ROOM_H):
			for x in range(ROOM_W):
				var tile: int = HULL if x == 0 or x == ROOM_W - 1 or y == 0 or y == ROOM_H - 1 else EMPTY
				if y >= 5 and y <= 8 and ((x == 0 and doors["left"]) or (x == ROOM_W - 1 and doors["right"])):
					tile = EMPTY
				if x >= 4 and x <= 7 and ((y == 0 and doors["up"]) or (y == ROOM_H - 1 and doors["down"])):
					tile = EMPTY
				if x >= 5 and x <= 6 and (doors["up"] or doors["down"]) and tile != HULL:
					tile = LADDER
				next_tiles[origin + Vector2i(x, y)] = tile
		var room: Dictionary = {
			"key": _key(cell), "kind": kind, "cell": cell,
			"orientation": module["orientation"], "rect": room_rect(cell),
			"doors": doors, "ladder": doors["up"] or doors["down"]
		}
		next_rooms.append(room)
		if kind == "cockpit":
			next_cockpit = Vector2(origin) + Vector2(3.0, 9.0)
			next_airlock = Vector2(origin) + Vector2(9.0, 9.0)
		if kind in TANK_KINDS:
			var previous: Dictionary = old_tanks.get(room["key"], {})
			if not previous.is_empty() and previous["kind"] == kind:
				next_tanks.append(previous.duplicate(true))
			else:
				next_tanks.append(_new_tank(room))
		var module_mass: float = float(ShipModel.MODULES[kind]["mass"])
		weighted_centre += Vector2(cell) * ShipModel.CELL_SIZE * module_mass
		mass += module_mass
	_modules = candidate
	_tiles = next_tiles
	rooms = next_rooms
	tanks = next_tanks
	_room_lookup.clear()
	for room in rooms:
		_room_lookup[room["cell"]] = room
	scene_bounds = Rect2(Vector2(module_origin(minimum)), Vector2((maximum - minimum + Vector2i.ONE) * MODULE_SIZE))
	cockpit_position = next_cockpit
	airlock_position = next_airlock
	_ship_com = weighted_centre / mass
	if not preserve:
		gravity_enabled = true
		tick = 0
	return true


func get_cell(x: int, y: int) -> int:
	return int(_tiles.get(Vector2i(x, y), VOID))


func is_solid(at: Vector2) -> bool:
	return get_cell(floori(at.x), floori(at.y)) in [VOID, HULL]


func can_stand(at: Vector2) -> bool:
	if not at.is_finite():
		return false
	for y in range(floori(at.y - BODY_HEIGHT + 0.01), floori(at.y - 0.01) + 1):
		for x in range(floori(at.x - BODY_WIDTH * 0.5 + 0.01), floori(at.x + BODY_WIDTH * 0.5 - 0.01) + 1):
			if get_cell(x, y) in [VOID, HULL]:
				return false
	return true


func has_floor(at: Vector2) -> bool:
	return is_solid(at + Vector2(-0.75, 0.04)) or is_solid(at + Vector2(0.75, 0.04))


func is_ladder(at: Vector2) -> bool:
	return get_cell(floori(at.x), floori(at.y)) == LADDER


func spawn_position() -> Vector2:
	return cockpit_position


func safe_position(preferred: Vector2) -> Vector2:
	# A removed room, closed hatch, or invalid saved point never strands the
	# player outside the hull. A standing or climbing survivor keeps its place.
	if can_stand(preferred) and (has_floor(preferred) or is_ladder(preferred) or is_ladder(preferred - Vector2(0, 1))):
		return preferred
	return spawn_position()


func _new_tank(room: Dictionary) -> Dictionary:
	var bounds: Rect2 = Rect2(room["rect"].position + Vector2(2.0, 1.4), Vector2(8.0, 3.0))
	var positions: PackedVector2Array = PackedVector2Array()
	var velocities: PackedVector2Array = PackedVector2Array()
	for i in range(PARTICLES_PER_TANK):
		var column: int = i % 16
		var row: int = int(i / 16)
		positions.append(Vector2(
			bounds.position.x + 0.32 + float(column) * (bounds.size.x - 0.64) / 15.0,
			bounds.end.y - DROPLET_RADIUS - float(row) * 0.46
		))
		velocities.append(Vector2.ZERO)
	return {
		"room_key": room["key"], "cell": room["cell"], "kind": room["kind"],
		"bounds": bounds, "positions": positions, "velocities": velocities,
		"effective_acceleration": Vector2(0.0, CABIN_GRAVITY)
	}


func step(dt: float, ship_angle: float, ship_world_accel: Vector2, ship_angular_velocity: float = 0.0, ship_angular_accel: float = 0.0) -> void:
	if not is_finite(dt) or dt <= 0.0 or not is_finite(ship_angle) or not ship_world_accel.is_finite() or not is_finite(ship_angular_velocity) or not is_finite(ship_angular_accel):
		return
	# Process all supplied time in bounded substeps. The game calls at 60 Hz;
	# no elapsed time is silently removed from the accepted simulation input.
	var substeps: int = maxi(1, ceili(dt / TANK_STEP))
	var h: float = dt / float(substeps)
	var local_linear: Vector2 = ship_world_accel.rotated(-ship_angle)
	for n in range(substeps):
		for tank in tanks:
			_step_tank(tank, h, local_linear, ship_angular_velocity, ship_angular_accel)
	tick += 1


func _frame_acceleration(position: Vector2, velocity: Vector2, linear: Vector2, omega: float, alpha: float) -> Vector2:
	var r: Vector2 = interior_to_ship(position) - _ship_com
	var v: Vector2 = velocity * WORLD_PER_CELL
	var rotation_terms: Vector2 = -2.0 * omega * Vector2(-v.y, v.x) - alpha * Vector2(-r.y, r.x) + omega * omega * r
	var acceleration: Vector2 = (-linear + rotation_terms) / WORLD_PER_CELL
	if gravity_enabled:
		acceleration.y += CABIN_GRAVITY
	return acceleration.limit_length(MAX_TANK_ACCELERATION)


func _step_tank(tank: Dictionary, dt: float, linear: Vector2, omega: float, alpha: float) -> void:
	var positions: PackedVector2Array = tank["positions"]
	var velocities: PackedVector2Array = tank["velocities"]
	var bounds: Rect2 = tank["bounds"]
	tank["effective_acceleration"] = _frame_acceleration(bounds.get_center(), Vector2.ZERO, linear, omega, alpha)
	for i in range(positions.size()):
		var acceleration: Vector2 = _frame_acceleration(positions[i], velocities[i], linear, omega, alpha)
		velocities[i] = ((velocities[i] + acceleration * dt) * exp(-0.08 * dt)).limit_length(MAX_DROPLET_SPEED)
		positions[i] += velocities[i] * dt
		_bound_droplet(positions, velocities, i, bounds)
	# Small, deterministic pair contacts keep droplets visibly distinct. This
	# preserves their count, but is not an incompressible water-volume solver.
	for pass_index in range(2):
		for i in range(positions.size()):
			for j in range(i + 1, positions.size()):
				var delta: Vector2 = positions[j] - positions[i]
				var distance_squared: float = delta.length_squared()
				var diameter: float = DROPLET_RADIUS * 2.0
				if distance_squared >= diameter * diameter:
					continue
				var distance: float = sqrt(maxf(distance_squared, 0.0))
				var normal: Vector2 = delta / distance if distance > 0.00001 else Vector2.RIGHT
				var correction: Vector2 = normal * (diameter - distance) * 0.5
				positions[i] -= correction
				positions[j] += correction
				var closing_speed: float = (velocities[j] - velocities[i]).dot(normal)
				if closing_speed < 0.0:
					var impulse: Vector2 = normal * closing_speed * 0.5
					velocities[i] += impulse
					velocities[j] -= impulse
		for i in range(positions.size()):
			_bound_droplet(positions, velocities, i, bounds)
	tank["positions"] = positions
	tank["velocities"] = velocities


func _bound_droplet(positions: PackedVector2Array, velocities: PackedVector2Array, i: int, bounds: Rect2) -> void:
	var point: Vector2 = positions[i]
	var velocity: Vector2 = velocities[i]
	var low: Vector2 = bounds.position + Vector2.ONE * DROPLET_RADIUS
	var high: Vector2 = bounds.end - Vector2.ONE * DROPLET_RADIUS
	if point.x < low.x:
		point.x = low.x
		velocity.x = maxf(0.0, -velocity.x * 0.12)
	elif point.x > high.x:
		point.x = high.x
		velocity.x = minf(0.0, -velocity.x * 0.12)
	if point.y < low.y:
		point.y = low.y
		velocity.y = maxf(0.0, -velocity.y * 0.12)
	elif point.y > high.y:
		point.y = high.y
		velocity.y = minf(0.0, -velocity.y * 0.12)
	positions[i] = point
	velocities[i] = velocity.limit_length(MAX_DROPLET_SPEED)


func water_count() -> int:
	var count: int = 0
	for tank in tanks:
		count += tank["positions"].size()
	return count


func _finite_number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))


func _integer_in_range(value: Variant, low: int, high: int) -> bool:
	return _finite_number(value) and float(value) == floorf(float(value)) and float(value) >= low and float(value) <= high


func _validated_modules(input: Array) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if input.is_empty() or input.size() > 153:
		return result
	var occupied: Dictionary = {}
	var cockpit_count: int = 0
	for raw in input:
		if not raw is Dictionary or not raw.get("kind") is String or not ShipModel.MODULES.has(raw["kind"]) or not raw.get("cell") is Vector2i:
			return []
		var cell: Vector2i = raw["cell"]
		if cell.x < ShipModel.MIN_CELL.x or cell.x > ShipModel.MAX_CELL.x or cell.y < ShipModel.MIN_CELL.y or cell.y > ShipModel.MAX_CELL.y or occupied.has(cell):
			return []
		if not _integer_in_range(raw.get("orientation", 0), 0, 3):
			return []
		occupied[cell] = true
		cockpit_count += 1 if raw["kind"] == "cockpit" else 0
		result.append({"kind": raw["kind"], "cell": cell, "orientation": int(raw.get("orientation", 0))})
	if cockpit_count != 1:
		return []
	var frontier: Array[Vector2i] = [result[0]["cell"]]
	var visited: Dictionary = {result[0]["cell"]: true}
	while not frontier.is_empty():
		var here: Vector2i = frontier.pop_back()
		for direction in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var neighbor: Vector2i = here + direction
			if occupied.has(neighbor) and not visited.has(neighbor):
				visited[neighbor] = true
				frontier.append(neighbor)
	if visited.size() != result.size():
		return []
	result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a["cell"].y != b["cell"].y:
			return a["cell"].y < b["cell"].y
		return a["cell"].x < b["cell"].x
	)
	return result


func matches_layout(modules: Array) -> bool:
	var candidate: Array[Dictionary] = _validated_modules(modules)
	return not candidate.is_empty() and candidate == _modules


func _encoded_modules() -> Array[Dictionary]:
	var encoded: Array[Dictionary] = []
	for module in _modules:
		encoded.append({"kind": module["kind"], "cell": [module["cell"].x, module["cell"].y], "orientation": module["orientation"]})
	return encoded


func to_dict() -> Dictionary:
	var encoded_tanks: Array[Dictionary] = []
	for tank in tanks:
		var positions: Array = []
		var velocities: Array = []
		for point in tank["positions"]:
			positions.append([point.x, point.y])
		for velocity in tank["velocities"]:
			velocities.append([velocity.x, velocity.y])
		var acceleration: Vector2 = tank["effective_acceleration"]
		encoded_tanks.append({"room_key": tank["room_key"], "kind": tank["kind"], "positions": positions, "velocities": velocities, "effective_acceleration": [acceleration.x, acceleration.y]})
	return {"version": SNAPSHOT_VERSION, "modules": _encoded_modules(), "gravity_enabled": gravity_enabled, "tick": tick, "tanks": encoded_tanks}


func _valid_pair(raw: Variant, limit: float) -> bool:
	return raw is Array and raw.size() == 2 and _finite_number(raw[0]) and _finite_number(raw[1]) and absf(float(raw[0])) <= limit and absf(float(raw[1])) <= limit


func from_dict(data: Dictionary, expected_modules: Array = []) -> bool:
	if not _integer_in_range(data.get("version"), SNAPSHOT_VERSION, SNAPSHOT_VERSION) or not data.get("modules") is Array or not data.get("tanks") is Array or not data.get("gravity_enabled") is bool:
		return false
	if not _integer_in_range(data.get("tick"), 0, 2147483647):
		return false
	var decoded_modules: Array[Dictionary] = []
	for raw in data["modules"]:
		if not raw is Dictionary or not _valid_pair(raw.get("cell"), 8.0):
			return false
		if not _integer_in_range(raw["cell"][0], -8, 8) or not _integer_in_range(raw["cell"][1], -4, 4):
			return false
		decoded_modules.append({"kind": raw.get("kind"), "cell": Vector2i(int(raw["cell"][0]), int(raw["cell"][1])), "orientation": raw.get("orientation")})
	var candidate: SunwakeInterior = get_script().new()
	if not candidate.rebuild(decoded_modules, false):
		return false
	if not expected_modules.is_empty() and not candidate.matches_layout(expected_modules):
		return false
	if data["tanks"].size() != candidate.tanks.size():
		return false
	var raw_tanks: Dictionary = {}
	for raw in data["tanks"]:
		if not raw is Dictionary or not raw.get("room_key") is String or raw_tanks.has(raw["room_key"]):
			return false
		raw_tanks[raw["room_key"]] = raw
	for tank in candidate.tanks:
		if not raw_tanks.has(tank["room_key"]):
			return false
		var raw: Dictionary = raw_tanks[tank["room_key"]]
		if raw.get("kind") != tank["kind"] or not raw.get("positions") is Array or not raw.get("velocities") is Array or raw["positions"].size() != PARTICLES_PER_TANK or raw["velocities"].size() != PARTICLES_PER_TANK:
			return false
		if not _valid_pair(raw.get("effective_acceleration"), MAX_TANK_ACCELERATION + 0.01):
			return false
		var acceleration: Vector2 = Vector2(float(raw["effective_acceleration"][0]), float(raw["effective_acceleration"][1]))
		if acceleration.length() > MAX_TANK_ACCELERATION + 0.01:
			return false
		var next_positions: PackedVector2Array = PackedVector2Array()
		var next_velocities: PackedVector2Array = PackedVector2Array()
		var bounds: Rect2 = tank["bounds"]
		for i in range(PARTICLES_PER_TANK):
			if not _valid_pair(raw["positions"][i], 200.0) or not _valid_pair(raw["velocities"][i], MAX_DROPLET_SPEED + 0.01):
				return false
			var point: Vector2 = Vector2(float(raw["positions"][i][0]), float(raw["positions"][i][1]))
			var velocity: Vector2 = Vector2(float(raw["velocities"][i][0]), float(raw["velocities"][i][1]))
			var low: Vector2 = bounds.position + Vector2.ONE * (DROPLET_RADIUS - 0.00001)
			var high: Vector2 = bounds.end - Vector2.ONE * (DROPLET_RADIUS - 0.00001)
			if point.x < low.x or point.x > high.x or point.y < low.y or point.y > high.y or velocity.length() > MAX_DROPLET_SPEED + 0.01:
				return false
			next_positions.append(point)
			next_velocities.append(velocity)
		tank["positions"] = next_positions
		tank["velocities"] = next_velocities
		tank["effective_acceleration"] = acceleration
	# Commit only once geometry, layout agreement, counts, and every particle
	# have passed validation. Rejected snapshots leave live state untouched.
	_modules = candidate._modules
	_tiles = candidate._tiles
	_room_lookup = candidate._room_lookup
	_ship_com = candidate._ship_com
	rooms = candidate.rooms
	tanks = candidate.tanks
	scene_bounds = candidate.scene_bounds
	cockpit_position = candidate.cockpit_position
	airlock_position = candidate.airlock_position
	gravity_enabled = data["gravity_enabled"]
	tick = int(data["tick"])
	return true
