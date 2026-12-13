extends RefCounted
class_name SunwakeShip

## Pure ship state. Position refers to the construction-grid origin; velocity
## refers to the centre of mass. Forces use the game's world-distance units.
const CELL_SIZE := Vector2(40.0, 28.0)
const MIN_CELL := Vector2i(-8, -4)
const MAX_CELL := Vector2i(8, 4)
const MODULES := {
	"cockpit": {"name": "Flight deck", "mass": 4.0, "power": -8.0, "color": Color("d9ad79"), "rcs_force": 900.0, "rcs_torque": 42000.0, "description": "Flight controls and manoeuvring thrusters."},
	"reactor": {"name": "Thermal reactor", "mass": 6.0, "power": 120.0, "color": Color("d77a4e"), "description": "Supplies power to engines and living spaces."},
	"engine": {"name": "Main engine", "mass": 3.0, "power": -60.0, "color": Color("83afb7"), "thrust": 1800.0, "description": "Forward thrust; extra engines need enough reactor power."},
	"cargo": {"name": "Cargo hold", "mass": 4.0, "power": -2.0, "color": Color("a19179"), "capacity": 30, "description": "Space for recovered supplies and station parts."},
	"habitat": {"name": "Living quarters", "mass": 5.0, "power": -12.0, "color": Color("ca956e"), "crew": 2, "description": "A warm place to rest between stations."},
	"greenhouse": {"name": "Greenhouse", "mass": 4.5, "power": -18.0, "color": Color("77b28b"), "description": "A home for plants recovered from sleeping stations."},
	"radiator": {"name": "Radiator", "mass": 2.0, "power": -4.0, "color": Color("9796bb"), "heat_rejection": 40.0, "description": "An exposed bank of cooling fins."},
}

var modules: Array[Dictionary] = [
	{"kind": "engine", "cell": Vector2i(-2, 0), "orientation": 0},
	{"kind": "reactor", "cell": Vector2i(-1, 0), "orientation": 0},
	{"kind": "cockpit", "cell": Vector2i(0, 0), "orientation": 0},
	{"kind": "habitat", "cell": Vector2i(1, 0), "orientation": 0},
]
var position := Vector2.ZERO
var velocity := Vector2.ZERO
var angle := 0.0
var angular_velocity := 0.0
var assist := true


func properties() -> Dictionary:
	var mass := 0.0
	var weighted_position := Vector2.ZERO
	var generation := 0.0
	var hotel_load := 0.0
	var engine_load := 0.0
	var nominal_thrust := 0.0
	var rcs_force := 0.0
	var rcs_torque := 0.0
	for module: Dictionary in modules:
		var definition: Dictionary = MODULES[module["kind"]]
		var module_mass := float(definition["mass"])
		mass += module_mass
		weighted_position += _module_position(module) * module_mass
		var module_power := float(definition["power"])
		generation += maxf(module_power, 0.0)
		if module["kind"] == "engine":
			engine_load += maxf(-module_power, 0.0)
		else:
			hotel_load += maxf(-module_power, 0.0)
		nominal_thrust += float(definition.get("thrust", 0.0))
		rcs_force += float(definition.get("rcs_force", 0.0))
		rcs_torque += float(definition.get("rcs_torque", 0.0))
	var com := weighted_position / maxf(mass, 0.001)
	var inertia := 0.0
	var rectangle_term := CELL_SIZE.length_squared() / 12.0
	for module: Dictionary in modules:
		var definition: Dictionary = MODULES[module["kind"]]
		inertia += float(definition["mass"]) * (rectangle_term + (_module_position(module) - com).length_squared())
	var engine_scale := clampf((generation - hotel_load) / maxf(engine_load, 0.001), 0.0, 1.0)
	var service_scale := clampf(generation / maxf(hotel_load, 0.001), 0.0, 1.0)
	return {
		"mass": mass, "com": com, "inertia": inertia,
		"thrust": nominal_thrust * engine_scale, "nominal_thrust": nominal_thrust,
		"power": generation - hotel_load - engine_load,
		"generation": generation, "demand": hotel_load + engine_load,
		"engine_scale": engine_scale, "rcs_force": rcs_force * service_scale,
		"rcs_torque": rcs_torque * service_scale,
	}


func get_module_at(cell: Vector2i) -> Dictionary:
	for module: Dictionary in modules:
		if module["cell"] == cell:
			return module.duplicate(true)
	return {}


func can_add(kind: String, cell: Vector2i) -> Dictionary:
	if not MODULES.has(kind):
		return {"ok": false, "reason": "Unknown module."}
	if not get_module_at(cell).is_empty():
		return {"ok": false, "reason": "That space already contains a module."}
	var candidate: Array[Dictionary] = modules.duplicate(true)
	candidate.append({"kind": kind, "cell": cell, "orientation": 0})
	var reason := _validation_reason(candidate)
	return {"ok": reason.is_empty(), "reason": reason}


func add_module(kind: String, cell: Vector2i) -> Dictionary:
	var result := can_add(kind, cell)
	if result["ok"]:
		modules.append({"kind": kind, "cell": cell, "orientation": 0})
	return result


func remove_module(cell: Vector2i) -> Dictionary:
	var candidate: Array[Dictionary] = modules.duplicate(true)
	var found := false
	for index in range(candidate.size()):
		if candidate[index]["cell"] == cell:
			candidate.remove_at(index)
			found = true
			break
	if not found:
		return {"ok": false, "reason": "There is no module here."}
	var reason := _validation_reason(candidate)
	if reason.is_empty():
		modules = candidate
	return {"ok": reason.is_empty(), "reason": reason}


func step(dt: float, controls: Dictionary) -> void:
	if not is_finite(dt) or dt <= 0.0:
		return
	var stats := properties()
	var mass := float(stats["mass"])
	var inertia := float(stats["inertia"])
	var com: Vector2 = stats["com"]
	var braking := bool(controls.get("brake", false))
	var throttle := 0.0 if braking else _axis(controls.get("throttle", 0.0))
	var strafe := 0.0 if braking else _axis(controls.get("strafe", 0.0))
	var turn := 0.0 if braking else _axis(controls.get("turn", 0.0))
	var local_force := Vector2.ZERO
	var engine_torque := 0.0
	# Reverse uses weaker integrated reverse jets. Orientation is a quarter turn.
	var engine_command := throttle if throttle >= 0.0 else throttle * 0.30
	for module: Dictionary in modules:
		if module["kind"] != "engine":
			continue
		var direction := Vector2.RIGHT.rotated(float(module["orientation"]) * PI * 0.5)
		var force := direction * float(MODULES["engine"]["thrust"]) * float(stats["engine_scale"]) * engine_command
		local_force += force
		engine_torque += (_module_position(module) - com).cross(force)
	var available_rcs := float(stats["rcs_force"])
	var rcs := Vector2(0.0, strafe * available_rcs)
	if assist or braking:
		var local_velocity := velocity.rotated(-angle)
		if is_zero_approx(throttle):
			rcs.x = -local_velocity.x * mass / dt
		if is_zero_approx(strafe):
			rcs.y = -local_velocity.y * mass / dt
	# Braking and strafing share one finite thruster budget, preventing instant stops.
	local_force += rcs.limit_length(available_rcs)
	var available_torque := float(stats["rcs_torque"])
	var control_torque := turn * available_torque
	if assist or braking:
		var target_spin := turn * 1.4
		control_torque = clampf((target_spin - angular_velocity) * inertia / dt - engine_torque, -available_torque, available_torque)
	var world_com := position + com.rotated(angle)
	velocity += local_force.rotated(angle) * dt / mass
	world_com += velocity * dt
	angular_velocity += (engine_torque + control_torque) * dt / inertia
	angle = wrapf(angle + angular_velocity * dt, -PI, PI)
	position = world_com - com.rotated(angle)


func to_dict() -> Dictionary:
	var encoded_modules: Array[Dictionary] = []
	for module: Dictionary in modules:
		var cell: Vector2i = module["cell"]
		encoded_modules.append({"kind": module["kind"], "cell": [cell.x, cell.y], "orientation": module["orientation"]})
	return {
		"version": 1, "modules": encoded_modules,
		"position": [position.x, position.y], "velocity": [velocity.x, velocity.y],
		"angle": angle, "angular_velocity": angular_velocity, "assist": assist,
	}


func from_dict(data: Dictionary) -> bool:
	# Decode everything into a candidate; failures never alter the current ship.
	if data.get("version") != 1 or not data.get("modules") is Array:
		return false
	var encoded_modules: Array = data["modules"]
	if encoded_modules.is_empty() or encoded_modules.size() > 153:
		return false
	var candidate: Array[Dictionary] = []
	for raw: Variant in encoded_modules:
		if not raw is Dictionary or not raw.get("kind") is String:
			return false
		if not _valid_pair(raw.get("cell"), 8.0):
			return false
		var cell_data: Array = raw["cell"]
		if float(cell_data[0]) != floorf(float(cell_data[0])) or float(cell_data[1]) != floorf(float(cell_data[1])):
			return false
		var rotation: Variant = raw.get("orientation", 0)
		if not _finite_number(rotation) or float(rotation) != floorf(float(rotation)) or float(rotation) < 0.0 or float(rotation) > 3.0:
			return false
		candidate.append({"kind": raw["kind"], "cell": Vector2i(int(cell_data[0]), int(cell_data[1])), "orientation": int(rotation)})
	if not _validation_reason(candidate).is_empty():
		return false
	if not _valid_pair(data.get("position"), 1.0e12) or not _valid_pair(data.get("velocity"), 1.0e6):
		return false
	if not _finite_number(data.get("angle")) or not _finite_number(data.get("angular_velocity")):
		return false
	if absf(float(data["angle"])) > 1.0e12 or absf(float(data["angular_velocity"])) > 1.0e5 or not data.get("assist") is bool:
		return false
	var saved_position: Array = data["position"]
	var saved_velocity: Array = data["velocity"]
	modules = candidate
	position = Vector2(float(saved_position[0]), float(saved_position[1]))
	velocity = Vector2(float(saved_velocity[0]), float(saved_velocity[1]))
	angle = wrapf(float(data["angle"]), -PI, PI)
	angular_velocity = float(data["angular_velocity"])
	assist = data["assist"]
	return true


func _validation_reason(candidate: Array[Dictionary]) -> String:
	var cells: Dictionary = {}
	var cockpit_count := 0
	var reactor_count := 0
	var engine_count := 0
	for module: Dictionary in candidate:
		if not MODULES.has(module["kind"]):
			return "Unknown module."
		var cell: Vector2i = module["cell"]
		if cell.x < MIN_CELL.x or cell.x > MAX_CELL.x or cell.y < MIN_CELL.y or cell.y > MAX_CELL.y:
			return "Outside the construction area."
		if cells.has(cell):
			return "Two modules occupy the same space."
		cells[cell] = true
		cockpit_count += 1 if module["kind"] == "cockpit" else 0
		reactor_count += 1 if module["kind"] == "reactor" else 0
		engine_count += 1 if module["kind"] == "engine" else 0
	if cockpit_count != 1:
		return "The ship needs exactly one flight deck."
	if reactor_count < 1:
		return "Keep at least one reactor aboard."
	if engine_count < 1:
		return "Keep at least one engine aboard."
	var frontier: Array[Vector2i] = [candidate[0]["cell"]]
	var visited: Dictionary = {candidate[0]["cell"]: true}
	while not frontier.is_empty():
		var cell: Vector2i = frontier.pop_back()
		for direction: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var neighbor := cell + direction
			if cells.has(neighbor) and not visited.has(neighbor):
				visited[neighbor] = true
				frontier.append(neighbor)
	if visited.size() != candidate.size():
		return "Every module must share an edge with the connected ship."
	return ""


func _module_position(module: Dictionary) -> Vector2:
	return Vector2(module["cell"]) * CELL_SIZE


func _axis(value: Variant) -> float:
	return clampf(float(value), -1.0, 1.0) if _finite_number(value) else 0.0


func _finite_number(value: Variant) -> bool:
	return (value is float or value is int) and is_finite(float(value))


func _valid_pair(value: Variant, limit: float) -> bool:
	if not value is Array or value.size() != 2:
		return false
	return _finite_number(value[0]) and _finite_number(value[1]) and absf(float(value[0])) <= limit and absf(float(value[1])) <= limit
