extends SceneTree

const Interior = preload("res://scripts/ship_interior.gd")
const Ship = preload("res://scripts/ship_model.gd")
var checks: int = 0
var failures: int = 0


func _init() -> void:
	call_deferred("_run")


func check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error("FAIL: " + label)


func _run() -> void:
	_test_topology()
	_test_room_changes()
	_test_tanks()
	_test_snapshots()
	print("Ship interior: %d/%d checks passed" % [checks - failures, checks])
	quit(1 if failures else 0)


func _make_interior():
	var interior = Interior.new()
	interior.rebuild(Ship.new().modules, false)
	return interior


func _test_topology() -> void:
	var ship = Ship.new()
	var interior = Interior.new()
	check(interior.rebuild(ship.modules, false), "existing flight modules produce an interior")
	check(interior.rooms.size() == ship.modules.size(), "every installed module owns one room")
	check(interior.scene_bounds == Rect2(-24, 0, 48, 10), "scene bounds include negative module coordinates")
	check(interior.module_cell_at(Vector2(-0.1, -0.1)) == Vector2i(-1, -1), "negative coordinates use floor division")
	check(interior.module_cell_at(Vector2(-12, -10)) == Vector2i(-1, -1), "negative module boundaries map exactly")
	check(interior.can_stand(interior.spawn_position()) and interior.has_floor(interior.spawn_position()), "cockpit spawn has body clearance and a floor")
	check(interior.can_stand(interior.airlock_position) and interior.has_floor(interior.airlock_position), "airlock has body clearance and a floor")
	check(interior.cockpit_position.distance_to(interior.airlock_position) >= 5.0, "cockpit and airlock are distinct interactions")
	var crossed: bool = true
	for i in range(420):
		crossed = crossed and interior.can_stand(Vector2(-21.0 + float(i) * 0.1, 9.0))
	check(crossed, "full astronaut body crosses every side door in the initial ship")
	check(interior.is_solid(Vector2(-24, 7)) and interior.is_solid(Vector2(23, 7)), "unconnected side walls remain closed")
	check(not interior.can_stand(Vector2(0.0, -2.0)), "outside the hull blocks walking")
	check(ship.add_module("cargo", Vector2i(1, -1)).ok, "ship accepts an upper room")
	check(ship.add_module("greenhouse", Vector2i(1, 1)).ok, "ship accepts a lower room")
	check(interior.rebuild(ship.modules), "vertical attachments rebuild the same module layout")
	var climb_clear: bool = true
	var ladder_continuous: bool = true
	for i in range(201):
		var feet: Vector2 = Vector2(18.0, -1.0 + float(i) * 0.1)
		climb_clear = climb_clear and interior.can_stand(feet)
		ladder_continuous = ladder_continuous and (interior.is_ladder(feet - Vector2(0, 0.1)) or interior.is_ladder(feet - Vector2(0, 1.0)))
	check(climb_clear, "astronaut body can pass through both vertical hatches")
	check(ladder_continuous, "upper and lower rooms have a continuous climbable ladder")
	check(interior.can_stand(Vector2(15, -1)) and interior.has_floor(Vector2(15, -1)), "upper room has a safe landing away from its hatch")
	check(interior.can_stand(Vector2(15, 19)) and interior.has_floor(Vector2(15, 19)), "lower room has a safe landing")
	var point: Vector2 = Vector2(-18.4, 6.2)
	var world_point: Vector2 = interior.interior_to_world(point, Vector2(320, -90), 0.7)
	check(interior.world_to_interior(world_point, Vector2(320, -90), 0.7).distance_to(point) < 0.0001, "signed interior/world transforms round trip under rotation")
	check(interior.interior_to_ship(Vector2(6, 5)) == Vector2.ZERO, "cockpit block centre matches the ship construction origin")
	var unchanged: Dictionary = interior.to_dict()
	var disconnected: Array = ship.modules.duplicate(true)
	disconnected.append({"kind": "cargo", "cell": Vector2i(8, 4), "orientation": 0})
	check(not interior.rebuild(disconnected) and interior.to_dict() == unchanged, "disconnected topology is rejected without mutation")


func _test_room_changes() -> void:
	var ship = Ship.new()
	var interior = _make_interior()
	for n in range(30):
		interior.step(1.0 / 60.0, 0.2, Vector2(18, -3))
	var old_tank: Dictionary = interior.tanks[0].duplicate(true)
	ship.add_module("greenhouse", Vector2i(1, -1))
	check(interior.rebuild(ship.modules), "adding an actual module adds its interior room")
	check(interior.water_count() == 2 * Interior.PARTICLES_PER_TANK, "new eligible room gets one declared tank fill")
	var kept: bool = false
	for tank in interior.tanks:
		if tank.room_key == old_tank.room_key:
			kept = tank.positions == old_tank.positions and tank.velocities == old_tank.velocities
	check(kept, "surviving room keeps droplet positions and velocities when layout grows")
	var removed_position: Vector2 = Vector2(15, -1)
	check(interior.can_stand(removed_position), "player can stand in the removable room before removal")
	check(ship.remove_module(Vector2i(1, -1)).ok and interior.rebuild(ship.modules), "valid room removal rebuilds the remaining hull")
	check(interior.water_count() == Interior.PARTICLES_PER_TANK, "removing a module removes only its own tank state")
	check(interior.safe_position(removed_position) == interior.spawn_position(), "player in removed room relocates to a safe cockpit spawn")
	var survivor: Vector2 = Vector2(15, 9)
	check(interior.safe_position(survivor) == survivor, "safe survivor position is preserved")
	check(interior.get_cell(18, 0) == Interior.HULL, "removed upper room closes the remaining roof")
	check(interior.matches_layout(ship.modules), "interior and ship expose a layout agreement check")


func _centroid(tank: Dictionary) -> Vector2:
	var centre: Vector2 = Vector2.ZERO
	for point in tank.positions:
		centre += point
	return centre / float(tank.positions.size())


func _all_bounded(interior) -> bool:
	for tank in interior.tanks:
		var bounds: Rect2 = tank.bounds
		var inner: Rect2 = bounds.grow(-Interior.DROPLET_RADIUS + 0.00002)
		for i in range(tank.positions.size()):
			if not tank.positions[i].is_finite() or not tank.velocities[i].is_finite() or not inner.has_point(tank.positions[i]) or tank.velocities[i].length() > Interior.MAX_DROPLET_SPEED + 0.001:
				return false
	return true


func _test_tanks() -> void:
	var baseline = _make_interior()
	var accelerated = _make_interior()
	var initial_count: int = baseline.water_count()
	for n in range(90):
		baseline.step(1.0 / 60.0, 0.0, Vector2.ZERO)
		accelerated.step(1.0 / 60.0, 0.0, Vector2(35.0, 0.0))
	check(_centroid(accelerated.tanks[0]).x < _centroid(baseline.tanks[0]).x - 0.25, "forward ship acceleration pushes onboard water toward the rear")
	check(accelerated.water_count() == initial_count and baseline.water_count() == initial_count, "translation and settling preserve droplet count")
	check(_all_bounded(accelerated) and _all_bounded(baseline), "droplets remain finite and inside their sealed tank")
	var rotated = _make_interior()
	rotated.step(1.0 / 60.0, PI * 0.5, Vector2(35.0, 0.0))
	check(absf(rotated.tanks[0].effective_acceleration.x) < 0.001 and rotated.tanks[0].effective_acceleration.y > Interior.CABIN_GRAVITY, "world acceleration rotates into the cabin frame")
	var free = _make_interior()
	free.gravity_enabled = false
	var initial: PackedVector2Array = free.tanks[0].positions.duplicate()
	for n in range(30):
		free.step(1.0 / 60.0, 0.4, Vector2.ZERO)
	check(free.tanks[0].positions == initial, "stationary zero-gravity tank does not invent downward acceleration")
	var spinning = _make_interior()
	spinning.gravity_enabled = false
	spinning.step(1.0 / 60.0, 0.0, Vector2.ZERO, 0.8, 0.0)
	check(spinning.tanks[0].effective_acceleration.x > 0.0, "rotation produces outward frame acceleration in the forward cabin")
	for n in range(180):
		spinning.step(1.0 / 60.0, float(n) * 0.03, Vector2(18, -12), 1.8, sin(float(n) * 0.1) * 3.0)
	check(spinning.water_count() == initial_count and _all_bounded(spinning), "combined rotation, angular acceleration, and translation stay bounded and conserve count")
	var first = _make_interior()
	var second = _make_interior()
	for n in range(45):
		first.step(1.0 / 60.0, 0.3, Vector2(8, 2), 0.2, -0.1)
		second.step(1.0 / 60.0, 0.3, Vector2(8, 2), 0.2, -0.1)
	check(first.to_dict() == second.to_dict(), "same-machine fixed input reproduces onboard material state")


func _test_snapshots() -> void:
	var original = _make_interior()
	for n in range(25):
		original.step(1.0 / 60.0, 0.2, Vector2(3, 2), 0.1, 0.05)
	var data: Variant = JSON.parse_string(JSON.stringify(original.to_dict()))
	var restored = Interior.new()
	check(data is Dictionary and restored.from_dict(data, Ship.new().modules), "interior snapshot loads through JSON and agrees with flight layout")
	check(restored.to_dict() == original.to_dict(), "snapshot preserves all room and tank state")
	for n in range(30):
		original.step(1.0 / 60.0, 0.2, Vector2(3, 2), 0.1, 0.05)
		restored.step(1.0 / 60.0, 0.2, Vector2(3, 2), 0.1, 0.05)
	check(restored.to_dict() == original.to_dict(), "snapshot continues the same onboard simulation")
	var unchanged: Dictionary = restored.to_dict()
	var bad: Dictionary = unchanged.duplicate(true)
	bad.tanks[0].positions[0][0] = NAN
	check(not restored.from_dict(bad) and restored.to_dict() == unchanged, "non-finite droplet snapshot is rejected atomically")
	bad = unchanged.duplicate(true)
	bad.tanks[0].positions[0][0] = -150.0
	check(not restored.from_dict(bad) and restored.to_dict() == unchanged, "escaped droplet snapshot is rejected atomically")
	bad = unchanged.duplicate(true)
	bad.tanks[0].positions.pop_back()
	check(not restored.from_dict(bad) and restored.to_dict() == unchanged, "snapshot cannot change conserved tank fill count")
	bad = unchanged.duplicate(true)
	bad.tanks[0].velocities[0] = [1000.0, 0.0]
	check(not restored.from_dict(bad) and restored.to_dict() == unchanged, "unbounded droplet velocity snapshot is rejected atomically")
	bad = unchanged.duplicate(true)
	bad.modules[0].cell = [7, 4]
	check(not restored.from_dict(bad) and restored.to_dict() == unchanged, "disconnected room snapshot is rejected atomically")
	var different_ship = Ship.new()
	different_ship.add_module("cargo", Vector2i(2, 0))
	check(not restored.from_dict(unchanged, different_ship.modules) and restored.to_dict() == unchanged, "interior snapshot cannot disagree with separately loaded ship modules")
