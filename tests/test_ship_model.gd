extends SceneTree

const Ship = preload("res://scripts/ship_model.gd")
var failures: Array[String] = []
var checks := 0


func _initialize() -> void:
	_test_builder()
	_test_mass_distribution()
	_test_flight()
	_test_power_and_torque()
	_test_save_validation()
	if failures.is_empty():
		print("SHIP MODEL: %d checks passed." % checks)
		quit(0)
	else:
		for failure: String in failures:
			push_error(failure)
		print("SHIP MODEL: %d of %d checks failed." % [failures.size(), checks])
		quit(1)


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures.append(message)


func _test_builder() -> void:
	var ship := Ship.new()
	_check(not ship.can_add("cargo", Vector2i(2, 1))["ok"], "Diagonal contact must not count as attachment.")
	_check(not ship.can_add("cargo", Vector2i(0, 0))["ok"], "An occupied cell must reject construction.")
	_check(not ship.can_add("unknown", Vector2i(0, 1))["ok"], "Unknown modules must be rejected.")
	_check(not ship.can_add("cargo", Vector2i(9, 0))["ok"], "Construction bounds must be enforced.")
	_check(ship.add_module("cargo", Vector2i(2, 0))["ok"], "An adjacent cargo module should attach.")
	var before: Dictionary = ship.to_dict()
	_check(not ship.remove_module(Vector2i(1, 0))["ok"], "Removing a bridge must not disconnect cargo.")
	_check(ship.to_dict() == before, "A rejected removal must not mutate the ship.")
	_check(not ship.remove_module(Vector2i.ZERO)["ok"], "The flight deck must be retained.")
	_check(not ship.remove_module(Vector2i(-1, 0))["ok"], "The final reactor must be retained.")
	_check(not ship.remove_module(Vector2i(-2, 0))["ok"], "The final engine must be retained.")
	_check(ship.remove_module(Vector2i(2, 0))["ok"], "An optional leaf module should be removable.")


func _test_mass_distribution() -> void:
	var ship := Ship.new()
	var properties: Dictionary = ship.properties()
	_check(is_equal_approx(properties["mass"], 18.0), "Starter ship mass should equal its module masses.")
	_check((properties["com"] as Vector2).is_equal_approx(Vector2(-280.0 / 18.0, 0.0)), "Centre of mass must be mass weighted.")
	_check(absf(float(properties["inertia"]) - 36020.4444444444) < 0.01, "Inertia must include module extent and the parallel-axis term.")
	ship.add_module("cargo", Vector2i(2, 0))
	var enlarged: Dictionary = ship.properties()
	_check(float(enlarged["mass"]) > float(properties["mass"]), "Adding a module must increase mass.")
	_check((enlarged["com"] as Vector2).x > (properties["com"] as Vector2).x, "Forward cargo must move COM forward.")
	_check(float(enlarged["inertia"]) > float(properties["inertia"]), "Distant cargo must increase inertia.")


func _test_flight() -> void:
	var light := Ship.new()
	var heavy := Ship.new()
	heavy.add_module("cargo", Vector2i(2, 0))
	light.assist = false
	heavy.assist = false
	light.step(0.1, {"throttle": 1.0})
	heavy.step(0.1, {"throttle": 1.0})
	_check(is_equal_approx(light.properties()["thrust"], heavy.properties()["thrust"]), "This mass comparison needs equal thrust.")
	_check(light.velocity.x > heavy.velocity.x, "Equal thrust must accelerate a lighter ship faster.")
	var drift := Ship.new()
	drift.assist = false
	drift.velocity = Vector2(70.0, -25.0)
	var initial_com: Vector2 = drift.position + drift.properties()["com"]
	for index in range(20):
		drift.step(0.05, {})
	_check(drift.velocity.is_equal_approx(Vector2(70.0, -25.0)), "Unassisted coasting must retain velocity without passive drag.")
	var end_com: Vector2 = drift.position + (drift.properties()["com"] as Vector2).rotated(drift.angle)
	_check(end_com.is_equal_approx(initial_com + Vector2(70.0, -25.0)), "Coasting must advance the COM by velocity times elapsed time.")
	drift.assist = true
	var old_velocity: Vector2 = drift.velocity
	drift.step(0.1, {})
	var maximum_change := float(drift.properties()["rcs_force"]) / float(drift.properties()["mass"]) * 0.1
	_check(drift.velocity.length() < old_velocity.length(), "Flight assist should slow an uncommanded drift.")
	_check(drift.velocity.distance_to(old_velocity) <= maximum_change + 0.0001, "Assisted braking must respect the thruster force budget.")
	drift.velocity = Vector2(0.1, 0.0)
	drift.step(0.1, {})
	_check(drift.velocity.length() < 0.00001, "Braking must stop without reversing a nearly stationary ship.")
	var turning := Ship.new()
	turning.assist = false
	turning.angular_velocity = 0.7
	var turning_com: Vector2 = turning.position + turning.properties()["com"]
	turning.step(0.2, {})
	_check(is_equal_approx(turning.angular_velocity, 0.7), "Unassisted spin must retain angular velocity.")
	_check((turning.position + (turning.properties()["com"] as Vector2).rotated(turning.angle)).is_equal_approx(turning_com), "Rotation alone must leave world COM stationary.")


func _test_power_and_torque() -> void:
	var ship := Ship.new()
	ship.add_module("engine", Vector2i(-3, 0))
	var limited: Dictionary = ship.properties()
	_check(float(limited["power"]) < 0.0 and float(limited["thrust"]) < float(limited["nominal_thrust"]), "Insufficient reactor output must reduce rated engine thrust.")
	ship.add_module("reactor", Vector2i(0, 1))
	_check(is_equal_approx(ship.properties()["thrust"], ship.properties()["nominal_thrust"]), "An extra reactor must restore full engine output when capacity is sufficient.")
	var central := Ship.new()
	var loaded := Ship.new()
	loaded.add_module("cargo", Vector2i(2, 0))
	central.assist = false
	loaded.assist = false
	central.step(0.1, {"turn": 1.0})
	loaded.step(0.1, {"turn": 1.0})
	_check(central.angular_velocity > loaded.angular_velocity, "Greater inertia must reduce angular acceleration under equal torque.")
	var asymmetric := Ship.new()
	asymmetric.add_module("engine", Vector2i(-2, 1))
	asymmetric.assist = false
	asymmetric.step(0.1, {"throttle": 1.0})
	_check(absf(asymmetric.angular_velocity) > 0.001, "Off-centre thrust must produce torque.")


func _test_save_validation() -> void:
	var original := Ship.new()
	original.add_module("greenhouse", Vector2i(1, 1))
	original.position = Vector2(104.5, -37.0)
	original.velocity = Vector2(12.0, 4.5)
	original.angle = 0.5
	original.angular_velocity = -0.15
	original.assist = false
	var snapshot: Dictionary = original.to_dict()
	var restored := Ship.new()
	var decoded: Variant = JSON.parse_string(JSON.stringify(snapshot))
	_check(restored.from_dict(decoded), "A saved JSON ship should reload successfully.")
	_check(restored.to_dict() == snapshot, "Save/load must preserve modules and flight state.")
	var invalid_cases: Array[Dictionary] = []
	invalid_cases.append({})
	invalid_cases.append({"version": 1, "modules": []})
	var invalid: Dictionary = snapshot.duplicate(true)
	invalid["modules"][0] = {"kind": "engine", "cell": "invalid"}
	invalid_cases.append(invalid)
	invalid = snapshot.duplicate(true)
	invalid["modules"][0].erase("kind")
	invalid_cases.append(invalid)
	invalid = snapshot.duplicate(true)
	invalid["modules"][0]["cell"] = [true, 0]
	invalid_cases.append(invalid)
	invalid = snapshot.duplicate(true)
	invalid["modules"][2]["kind"] = "cargo"
	invalid_cases.append(invalid)
	invalid = snapshot.duplicate(true)
	invalid["position"][0] = NAN
	invalid_cases.append(invalid)
	invalid = snapshot.duplicate(true)
	invalid["modules"][0]["cell"] = [8, 4]
	invalid_cases.append(invalid)
	invalid = snapshot.duplicate(true)
	invalid["modules"][0]["cell"] = [-2.5, 0]
	invalid_cases.append(invalid)
	invalid = snapshot.duplicate(true)
	invalid["modules"][0]["kind"] = "imaginary"
	invalid_cases.append(invalid)
	invalid = snapshot.duplicate(true)
	invalid["velocity"] = [0.0, INF]
	invalid_cases.append(invalid)
	invalid = snapshot.duplicate(true)
	invalid["modules"][0]["orientation"] = 0.5
	invalid_cases.append(invalid)
	invalid = snapshot.duplicate(true)
	invalid["assist"] = "yes"
	invalid_cases.append(invalid)
	invalid = snapshot.duplicate(true)
	invalid["modules"][1]["cell"] = invalid["modules"][0]["cell"].duplicate()
	invalid_cases.append(invalid)
	for bad: Dictionary in invalid_cases:
		_check(not restored.from_dict(bad), "Invalid saved ship must be rejected.")
		_check(restored.to_dict() == snapshot, "Invalid load must not partially mutate the current ship.")
