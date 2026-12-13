extends RefCounted
class_name SunwakeMaterials

## SUNWAKE's small, deterministic interior material model.
## Temperatures use degrees Celsius. HU are deliberately arbitrary game heat
## units: every occupied cell has capacity 1 HU/degree, with 32 HU of latent
## heat for water/ice. The idealized tool transfers HU one-for-one to/from a
## finite reservoir; electrical work and losses are outside this model.
## Liquid motion is a mass-conserving cellular approximation under downward
## interior gravity. Pressure is one compartment value, not CFD. Empty space
## does not instantly cool objects; radiation, gas heat transfer, fluid surface
## tension, structural stress, and pressure forces are not simulated here.

const W: int = 96
const H: int = 48
const CELL_COUNT: int = W * H
# Godot reserves Material as a native class name, so use MaterialType here.
enum MaterialType { EMPTY, METAL, GLASS, WATER, ICE }
const EMPTY: int = MaterialType.EMPTY
const METAL: int = MaterialType.METAL
const GLASS: int = MaterialType.GLASS
const WATER: int = MaterialType.WATER
const ICE: int = MaterialType.ICE

const LEFT: int = 8
const RIGHT: int = 89
const ROOF: int = 6
const FLOOR: int = 40
const LATENT_HEAT: float = 32.0
const MIN_TEMP: float = -60.0
const MAX_TEMP: float = 300.0
const TOOL_CAPACITY: float = 3000.0
const INITIAL_TOOL_HEAT: float = 1800.0
const TOOL_RATE: float = 500.0
const MATERIAL_STEP: float = 0.05
const REPAIR_RATE: float = 16.0
const SNAPSHOT_VERSION: int = 1
const POWER_SWITCH_CELL: Vector2i = Vector2i(24, 35)
const RECOVERY_CELL: Vector2i = Vector2i(78, 35)

var cells: PackedByteArray = PackedByteArray()
var temperatures: PackedFloat32Array = PackedFloat32Array()
var pressure: float = 0.68
var power_on: bool = false
var heat_reservoir: float = INITIAL_TOOL_HEAT
var total_tool_capacity: float = TOOL_CAPACITY
var tick: int = 0

var _thermal_energy: PackedFloat32Array = PackedFloat32Array()
var _repair_template: PackedByteArray = PackedByteArray()
var _moved: PackedByteArray = PackedByteArray()
var _gate_cells: Array[Vector2i] = []
var _tool_offsets: Array[Vector2i] = []
var _material_accumulator: float = 0.0
var _material_tick: int = 0
var _patch_credit: float = 1.0
var _cut_credit: float = 1.0


func _init() -> void:
	reset()


func reset() -> void:
	cells.resize(CELL_COUNT)
	cells.fill(EMPTY)
	temperatures.resize(CELL_COUNT)
	temperatures.fill(20.0)
	_thermal_energy.resize(CELL_COUNT)
	_thermal_energy.fill(0.0)
	_repair_template.resize(CELL_COUNT)
	_repair_template.fill(EMPTY)
	_moved.resize(CELL_COUNT)
	_moved.fill(0)
	_gate_cells.clear()
	_tool_offsets.clear()
	pressure = 0.68
	power_on = false
	heat_reservoir = INITIAL_TOOL_HEAT
	total_tool_capacity = TOOL_CAPACITY
	tick = 0
	_material_tick = 0
	_material_accumulator = 0.0
	_patch_credit = 1.0
	_cut_credit = 1.0

	for x in range(LEFT, RIGHT + 1):
		_place_structure(x, ROOF, METAL)
		_place_structure(x, FLOOR, METAL)
		_place_structure(x, FLOOR + 1, METAL)
	for y in range(ROOF, FLOOR + 1):
		_place_structure(LEFT, y, METAL)
		_place_structure(RIGHT, y, METAL)
	for x in range(60, 76):
		_place_structure(x, ROOF, GLASS)
	# Keep the original hull template so patching can restore this breach and
	# later player cuts, without creating arbitrary blocks throughout a room.
	for y in range(23, 27):
		set_cell(RIGHT, y, EMPTY)
	for x in range(42, 45):
		for y in range(28, 40):
			set_cell(x, y, ICE, -12.0)
			_gate_cells.append(Vector2i(x, y))
	for x in range(16, 28):
		for y in range(36, 40):
			set_cell(x, y, WATER, 8.0)
	# A small finite warm machine is available as a heat source for the tool.
	# Turning on electrical power only enables the air supply, not free heat.
	for x in range(67, 71):
		for y in range(37, 40):
			_place_structure(x, y, METAL, 65.0)
	for y in range(-2, 3):
		for x in range(-2, 3):
			if x * x + y * y <= 4:
				_tool_offsets.append(Vector2i(x, y))
	_tool_offsets.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		if a.length_squared() != b.length_squared():
			return a.length_squared() < b.length_squared()
		if a.y != b.y:
			return a.y < b.y
		return a.x < b.x
	)


func index(x: int, y: int) -> int:
	return y * W + x


func _in_bounds(x: int, y: int) -> bool:
	return x >= 0 and x < W and y >= 0 and y < H


func get_cell(x: int, y: int) -> int:
	# The edge of the finite simulation is closed, so transport never silently
	# drops water or its heat outside an array.
	if not _in_bounds(x, y):
		return METAL
	return cells[index(x, y)]


func set_cell(x: int, y: int, material: int, temp: float = 20.0) -> void:
	if not _in_bounds(x, y) or material < EMPTY or material > ICE or not is_finite(temp):
		return
	var i: int = index(x, y)
	cells[i] = material
	if material == EMPTY:
		temperatures[i] = 20.0
		_thermal_energy[i] = 0.0
	elif material == ICE:
		temperatures[i] = clampf(temp, MIN_TEMP, 0.0)
		_thermal_energy[i] = temperatures[i]
	elif material == WATER:
		temperatures[i] = clampf(temp, 0.0, MAX_TEMP)
		_thermal_energy[i] = LATENT_HEAT + temperatures[i]
	else:
		temperatures[i] = clampf(temp, MIN_TEMP, MAX_TEMP)
		_thermal_energy[i] = temperatures[i]


func _place_structure(x: int, y: int, material: int, temp: float = 0.0) -> void:
	set_cell(x, y, material, temp)
	_repair_template[index(x, y)] = material


func step(dt: float) -> void:
	if not is_finite(dt) or dt <= 0.0:
		return
	# The caller uses a fixed 60 Hz step. Limit a stray large delta so returning
	# from a paused application cannot run an unbounded catch-up loop.
	var elapsed: float = minf(dt, 0.25)
	tick += 1
	var leaks: int = _breach_count()
	if leaks > 0:
		# Outflow approaches zero as the compartment empties. This is a finite
		# pressure loss, not a permanent force applied by vacuum.
		pressure *= exp(-0.20 * float(leaks) * elapsed)
	elif power_on:
		# A regulated station air supply; the pump has a hull-open interlock.
		pressure += (1.0 - pressure) * (1.0 - exp(-0.8 * elapsed))
	pressure = clampf(pressure, 0.0, 1.0)
	_material_accumulator += elapsed
	while _material_accumulator + 0.000000001 >= MATERIAL_STEP:
		_material_accumulator = maxf(0.0, _material_accumulator - MATERIAL_STEP)
		_material_tick += 1
		_conduct_heat(MATERIAL_STEP)
		_flow_water()


func _breach_count() -> int:
	var count: int = 0
	for x in range(LEFT, RIGHT + 1):
		if not _gas_seal(get_cell(x, ROOF)):
			count += 1
		if not _gas_seal(get_cell(x, FLOOR)):
			count += 1
	for y in range(ROOF + 1, FLOOR):
		if not _gas_seal(get_cell(LEFT, y)):
			count += 1
		if not _gas_seal(get_cell(RIGHT, y)):
			count += 1
	return count


func _gas_seal(material: int) -> bool:
	return material == METAL or material == GLASS or material == ICE


func _conductivity(material: int) -> float:
	match material:
		METAL: return 2.0
		GLASS: return 0.18
		WATER: return 0.7
		ICE: return 0.6
	return 0.0


func _conduct_heat(dt: float) -> void:
	# Each neighbor pair is visited once. Equal and opposite HU transfers are
	# clamped before application, rather than discarding energy at a limit.
	for y in range(H):
		for x in range(W):
			var i: int = index(x, y)
			if cells[i] == EMPTY:
				continue
			if x + 1 < W:
				_exchange_heat(i, i + 1, dt)
			if y + 1 < H:
				_exchange_heat(i, i + W, dt)


func _exchange_heat(a: int, b: int, dt: float) -> void:
	if cells[b] == EMPTY:
		return
	var difference: float = temperatures[a] - temperatures[b]
	if absf(difference) < 0.00001:
		return
	var conductance: float = minf(_conductivity(cells[a]), _conductivity(cells[b]))
	var amount: float = absf(difference) * minf(conductance * dt, 0.5)
	var source: int = a if difference > 0.0 else b
	var destination: int = b if difference > 0.0 else a
	amount = minf(amount, _thermal_energy[source] - MIN_TEMP)
	amount = minf(amount, _maximum_energy(cells[destination]) - _thermal_energy[destination])
	if amount <= 0.0:
		return
	_thermal_energy[source] -= amount
	_thermal_energy[destination] += amount
	_refresh_temperature(source)
	_refresh_temperature(destination)


func _maximum_energy(material: int) -> float:
	return MAX_TEMP + LATENT_HEAT if material == ICE or material == WATER else MAX_TEMP


func _refresh_temperature(i: int) -> void:
	match cells[i]:
		ICE:
			if _thermal_energy[i] >= LATENT_HEAT:
				cells[i] = WATER
				temperatures[i] = _thermal_energy[i] - LATENT_HEAT
			else:
				temperatures[i] = minf(0.0, _thermal_energy[i])
		WATER:
			if _thermal_energy[i] <= 0.0:
				cells[i] = ICE
				temperatures[i] = _thermal_energy[i]
			else:
				temperatures[i] = maxf(0.0, _thermal_energy[i] - LATENT_HEAT)
		_:
			temperatures[i] = _thermal_energy[i]


func _flow_water() -> void:
	_moved.fill(0)
	var reverse: bool = (_material_tick % 2) == 0
	for y in range(H - 2, -1, -1):
		for column in range(W):
			var x: int = W - 1 - column if reverse else column
			var i: int = index(x, y)
			if cells[i] != WATER or _moved[i] != 0:
				continue
			var direction: int = -1 if ((x + y + _material_tick) % 2) == 0 else 1
			if _try_move(i, x, y + 1):
				continue
			if _try_move(i, x + direction, y + 1):
				continue
			if _try_move(i, x - direction, y + 1):
				continue
			if _try_move(i, x + direction, y):
				continue
			_try_move(i, x - direction, y)


func _try_move(source: int, x: int, y: int) -> bool:
	if not _in_bounds(x, y):
		return false
	var destination: int = index(x, y)
	if cells[destination] != EMPTY:
		return false
	cells[destination] = cells[source]
	temperatures[destination] = temperatures[source]
	_thermal_energy[destination] = _thermal_energy[source]
	cells[source] = EMPTY
	temperatures[source] = 20.0
	_thermal_energy[source] = 0.0
	_moved[destination] = 1
	return true


func apply_tool(cell: Vector2i, tool: String, dt: float) -> Dictionary:
	if not _in_bounds(cell.x, cell.y) or not is_finite(dt) or dt <= 0.0:
		return {"ok": false, "reason": "Aim inside the work area."}
	match tool:
		"heat": return _apply_thermal_tool(cell, dt, true)
		"cool": return _apply_thermal_tool(cell, dt, false)
		"patch": return _apply_structure_tool(cell, dt, true)
		"cut": return _apply_structure_tool(cell, dt, false)
	return {"ok": false, "reason": "Unknown tool."}


func _apply_thermal_tool(cell: Vector2i, dt: float, heating: bool) -> Dictionary:
	var candidates: Array[int] = []
	for offset in _tool_offsets:
		var position: Vector2i = cell + offset
		if _in_bounds(position.x, position.y):
			var i: int = index(position.x, position.y)
			if cells[i] != EMPTY:
				candidates.append(i)
	if candidates.is_empty():
		return {"ok": false, "reason": "Aim at ice, water, or a solid surface."}
	var available: float = heat_reservoir if heating else total_tool_capacity - heat_reservoir
	if available < 0.0001:
		return {"ok": false, "reason": "Heat store empty: collect warmth with Cool." if heating else "Heat store full: release warmth with Heat."}
	var requested: float = minf(TOOL_RATE * minf(dt, 0.25), available)
	var share: float = requested / float(candidates.size())
	var transferred: float = 0.0
	for i in candidates:
		var limit: float = _maximum_energy(cells[i]) - _thermal_energy[i] if heating else _thermal_energy[i] - MIN_TEMP
		var amount: float = minf(share, maxf(0.0, limit))
		_thermal_energy[i] += amount if heating else -amount
		transferred += amount
		_refresh_temperature(i)
	heat_reservoir += -transferred if heating else transferred
	# This clamp only removes roundoff after the transfer was budgeted above.
	heat_reservoir = clampf(heat_reservoir, 0.0, total_tool_capacity)
	return {"ok": transferred > 0.00001, "reason": "Transferring heat." if transferred > 0.00001 else "Material temperature limit reached.", "heat_transferred": transferred}


func _apply_structure_tool(cell: Vector2i, dt: float, patching: bool) -> Dictionary:
	var candidates: Array[int] = []
	for offset in _tool_offsets:
		var position: Vector2i = cell + offset
		if not _in_bounds(position.x, position.y):
			continue
		var i: int = index(position.x, position.y)
		if patching:
			if _repair_template[i] != EMPTY and cells[i] == EMPTY:
				candidates.append(i)
		elif cells[i] == METAL or cells[i] == GLASS:
			candidates.append(i)
	if candidates.is_empty():
		return {"ok": false, "reason": "Aim at a gap in the hull or an original panel." if patching else "Cut works on metal and glass; use Heat on ice."}
	if patching:
		_patch_credit = minf(4.0, _patch_credit + REPAIR_RATE * minf(dt, 0.25))
	else:
		_cut_credit = minf(4.0, _cut_credit + REPAIR_RATE * minf(dt, 0.25))
	var budget: int = int(_patch_credit if patching else _cut_credit)
	var changed: int = mini(budget, candidates.size())
	for n in range(changed):
		var i: int = candidates[n]
		# Patches add suit-carried material at 0 C. Cuts remove material and its
		# stored heat from this local domain; these are explicit mass exchanges.
		set_cell(i % W, int(i / W), _repair_template[i] if patching else EMPTY, 0.0)
	if patching:
		_patch_credit -= float(changed)
	else:
		_cut_credit -= float(changed)
	return {"ok": true, "reason": "Patching hull." if patching else "Cutting panel.", "changed_cells": changed}


func toggle_power() -> void:
	power_on = not power_on


func _remaining_gate_ice() -> int:
	var remaining: int = 0
	for cell in _gate_cells:
		if get_cell(cell.x, cell.y) == ICE:
			remaining += 1
	return remaining


func _gate_has_passage() -> bool:
	# The first mission requires a walkable four-cell floor-level passage.
	# A high hole alone is not enough: the starter astronaut cannot reach every
	# possible opening in this twelve-cell barrier with its current jump.
	for y in range(36, 40):
		for x in range(42, 45):
			if _gas_seal(get_cell(x, y)):
				return false
	return true


func is_restored() -> bool:
	return power_on and pressure >= 0.75 and _breach_count() == 0 and _gate_has_passage()


func status() -> Dictionary:
	var water_count: int = 0
	var ice_count: int = 0
	var world_heat: float = 0.0
	for i in range(CELL_COUNT):
		if cells[i] == WATER:
			water_count += 1
		elif cells[i] == ICE:
			ice_count += 1
		if cells[i] != EMPTY:
			world_heat += float(_thermal_energy[i])
	return {
		"pressure": pressure, "power_on": power_on,
		"heat_reservoir": heat_reservoir, "total_tool_capacity": total_tool_capacity,
		"breach_cells": _breach_count(), "ice_gate_remaining": _remaining_gate_ice(),
		"ice_gate_total": _gate_cells.size(), "gate_clear": _gate_has_passage(),
		"restored": is_restored(), "water_cells": water_count, "ice_cells": ice_count,
		"world_heat": world_heat, "combined_heat": world_heat + heat_reservoir,
		"heat_unit": "HU", "temperature_unit": "C", "tick": tick,
		"pump_interlocked": power_on and _breach_count() > 0
	}


func to_dict() -> Dictionary:
	# Plain arrays survive a JSON round trip; no Godot object deserialization is
	# necessary. The fixed hull template and tool brush derive from reset().
	# Godot's JSON number parser can round a float64 even in full-precision
	# mode. Preserve five scalar doubles as explicit bytes for exact replay.
	var scalars: PackedFloat64Array = PackedFloat64Array([
		pressure, heat_reservoir, _material_accumulator, _patch_credit, _cut_credit
	])
	return {
		"version": SNAPSHOT_VERSION, "width": W, "height": H,
		"cells": Array(cells), "temperatures": Array(temperatures),
		"thermal_energy": Array(_thermal_energy), "pressure": pressure,
		"power_on": power_on, "heat_reservoir": heat_reservoir,
		"total_tool_capacity": total_tool_capacity, "tick": tick,
		"material_tick": _material_tick, "material_accumulator": _material_accumulator,
		"patch_credit": _patch_credit, "cut_credit": _cut_credit,
		"scalar_bits": scalars.to_byte_array().hex_encode()
	}


func _finite_number(value: Variant) -> bool:
	return (typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT) and is_finite(float(value))


func _bounded_number(value: Variant, lower: float, upper: float) -> bool:
	return _finite_number(value) and float(value) >= lower and float(value) <= upper


func _whole_number(value: Variant, lower: int, upper: int) -> bool:
	return _bounded_number(value, float(lower), float(upper)) and float(value) == floorf(float(value))


func from_dict(data: Dictionary) -> bool:
	# Validate every field into temporary arrays before changing live state.
	# A corrupt or partial save must leave the current mission untouched.
	if not _whole_number(data.get("version"), SNAPSHOT_VERSION, SNAPSHOT_VERSION):
		return false
	if not _whole_number(data.get("width"), W, W) or not _whole_number(data.get("height"), H, H):
		return false
	for key in ["cells", "temperatures", "thermal_energy"]:
		if not data.get(key) is Array or data[key].size() != CELL_COUNT:
			return false
	if typeof(data.get("power_on")) != TYPE_BOOL:
		return false
	if not _bounded_number(data.get("pressure"), 0.0, 1.0):
		return false
	if not _bounded_number(data.get("total_tool_capacity"), TOOL_CAPACITY, TOOL_CAPACITY):
		return false
	if not _bounded_number(data.get("heat_reservoir"), 0.0, TOOL_CAPACITY):
		return false
	if not _whole_number(data.get("tick"), 0, 2147483647) or not _whole_number(data.get("material_tick"), 0, 2147483647):
		return false
	if not _bounded_number(data.get("material_accumulator"), 0.0, MATERIAL_STEP):
		return false
	if not _bounded_number(data.get("patch_credit"), 0.0, 4.0) or not _bounded_number(data.get("cut_credit"), 0.0, 4.0):
		return false
	if typeof(data.get("scalar_bits")) != TYPE_STRING or data["scalar_bits"].length() != 80:
		return false
	for character in data["scalar_bits"]:
		if not character in "0123456789abcdef":
			return false
	var scalar_bytes: PackedByteArray = data["scalar_bits"].hex_decode()
	var next_scalars: PackedFloat64Array = PackedFloat64Array()
	var scalar_keys: Array[String] = ["pressure", "heat_reservoir", "material_accumulator", "patch_credit", "cut_credit"]
	var scalar_limits: Array[float] = [1.0, TOOL_CAPACITY, MATERIAL_STEP, 4.0, 4.0]
	for n in range(5):
		var scalar: float = scalar_bytes.decode_double(n * 8)
		if not _bounded_number(scalar, 0.0, scalar_limits[n]):
			return false
		if absf(scalar - float(data[scalar_keys[n]])) > 0.000001:
			return false
		next_scalars.append(scalar)
	var next_cells: PackedByteArray = PackedByteArray()
	var next_temperatures: PackedFloat32Array = PackedFloat32Array()
	var next_energy: PackedFloat32Array = PackedFloat32Array()
	next_cells.resize(CELL_COUNT)
	next_temperatures.resize(CELL_COUNT)
	next_energy.resize(CELL_COUNT)
	for i in range(CELL_COUNT):
		if not _whole_number(data["cells"][i], EMPTY, ICE):
			return false
		var material: int = int(data["cells"][i])
		if not _bounded_number(data["temperatures"][i], MIN_TEMP, MAX_TEMP):
			return false
		if not _bounded_number(data["thermal_energy"][i], MIN_TEMP, _maximum_energy(material)):
			return false
		var temperature: float = float(data["temperatures"][i])
		var energy: float = float(data["thermal_energy"][i])
		var expected: float = energy
		if material == EMPTY:
			if absf(energy) > 0.0001:
				return false
			expected = 20.0
		elif material == ICE:
			if energy >= LATENT_HEAT:
				return false
			expected = minf(0.0, energy)
		elif material == WATER:
			if energy <= 0.0:
				return false
			expected = maxf(0.0, energy - LATENT_HEAT)
		if absf(temperature - expected) > 0.001:
			return false
		next_cells[i] = material
		next_temperatures[i] = temperature
		next_energy[i] = energy
	cells = next_cells
	temperatures = next_temperatures
	_thermal_energy = next_energy
	pressure = next_scalars[0]
	power_on = data["power_on"]
	heat_reservoir = next_scalars[1]
	total_tool_capacity = TOOL_CAPACITY
	tick = int(data["tick"])
	_material_tick = int(data["material_tick"])
	_material_accumulator = next_scalars[2]
	_patch_credit = next_scalars[3]
	_cut_credit = next_scalars[4]
	_moved.fill(0)
	return true
