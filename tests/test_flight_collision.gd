extends SceneTree

const Collision = preload("res://scripts/flight_collision.gd")
const STATION := Rect2(100, -40, 60, 80)
var failures: Array[String] = []
var checks := 0


func _initialize() -> void:
	var hit: Dictionary = Collision.resolve(Vector2.ZERO, Vector2(300, 0), Vector2(300, 0), 10, [], STATION)
	_check(hit["hit"] and is_equal_approx(hit["fraction"], 0.3), "Fast station crossing must hit the entry face.")
	_check(hit["position"].x < 90.0 and hit["normal"] == Vector2.LEFT, "Station impact must stop outside the expanded hull.")
	_check(is_equal_approx(hit["velocity"].x, -75.0), "Normal impact velocity must use restitution.")
	hit = Collision.resolve(Vector2(300, 0), Vector2.ZERO, Vector2(-300, 0), 10, [], STATION)
	_check(hit["hit"] and hit["normal"] == Vector2.RIGHT and hit["position"].x > 170.0, "Reverse station crossing must hit its opposite face.")
	hit = Collision.resolve(Vector2.ZERO, Vector2(300, 0), Vector2(300, 0), 10, [Vector3(150, 0, 20)], Rect2())
	_check(hit["hit"] and is_equal_approx(hit["fraction"], 0.4), "Fast rock crossing must not tunnel through the rock.")
	_check(hit["position"].x < 120.0 and hit["normal"] == Vector2.LEFT, "Rock impact must stop before the circle surface.")
	hit = Collision.resolve(Vector2(300, 0), Vector2.ZERO, Vector2(-300, 0), 10, [Vector3(150, 0, 20)], Rect2())
	_check(hit["hit"] and hit["normal"] == Vector2.RIGHT, "Reverse rock crossing must report the opposite normal.")
	hit = Collision.resolve(Vector2.ZERO, Vector2(500, 0), Vector2(500, 0), 10, [Vector3(200, 0, 20), Vector3(100, 0, 20)], Rect2(300, -50, 80, 100))
	_check(hit["hit"] and is_equal_approx(hit["fraction"], 0.14), "The nearest hit must win regardless of obstacle order.")
	hit = Collision.resolve(Vector2(0, 31), Vector2(300, 31), Vector2(300, 0), 10, [Vector3(150, 0, 20)], Rect2())
	_check(not hit["hit"] and hit["position"] == Vector2(300, 31), "A near miss must retain the requested endpoint.")
	hit = Collision.resolve(Vector2(0, 30), Vector2(300, 30), Vector2(300, 0), 10, [Vector3(150, 0, 20)], Rect2())
	_check(not hit["hit"], "Exact tangency must not produce a spurious collision.")
	hit = Collision.resolve(Vector2.ZERO, Vector2(0.00000001, 0), Vector2.ZERO, 10, [], STATION)
	_check(not hit["hit"] and hit["normal"].is_finite(), "Near-zero movement must not divide by zero.")
	hit = Collision.resolve(Vector2(150, 0), Vector2(150, 0), Vector2.ZERO, 10, [Vector3(150, 0, 20)], Rect2())
	_check(hit["hit"] and hit["fraction"] == 0.0 and hit["normal"].is_finite(), "Starting at a rock centre requires a finite separation normal.")
	_check(hit["position"].distance_to(Vector2(150, 0)) > 30.0, "Starting rock overlap must move completely outside the collision circle.")
	hit = Collision.resolve(Vector2(140, 0), Vector2(140, 0), Vector2.ZERO, 10, [], STATION)
	_check(hit["hit"] and hit["fraction"] == 0.0 and hit["position"].x > 170.0, "Starting station overlap must separate through the nearest edge.")
	hit = Collision.resolve(Vector2(120, 0), Vector2(100, 0), Vector2(-20, 0), 10, [Vector3(150, 0, 20)], Rect2())
	_check(not hit["hit"] and hit["velocity"] == Vector2(-20, 0), "A circle boundary moving away must neither bounce nor stick.")
	hit = Collision.resolve(Vector2(90, 0), Vector2(70, 0), Vector2(-20, 0), 10, [], STATION)
	_check(not hit["hit"] and hit["velocity"] == Vector2(-20, 0), "A rectangle boundary moving away must neither bounce nor stick.")
	hit = Collision.resolve(Vector2(80, -50), Vector2(200, -50), Vector2(120, 0), 10, [], STATION)
	_check(not hit["hit"], "A path along the station edge must be allowed to slide.")
	hit = Collision.resolve(Vector2(120, 0), Vector2(140, 0), Vector2(20, 0), 10, [Vector3(150, 0, 20)], Rect2())
	_check(hit["hit"] and hit["fraction"] == 0.0, "Moving inward from a circle boundary must collide immediately.")
	hit = Collision.resolve(Vector2(90, 0), Vector2(100, 0), Vector2(10, 0), 10, [], STATION)
	_check(hit["hit"] and hit["fraction"] == 0.0, "Moving inward from a box boundary must collide immediately.")
	hit = Collision.resolve(Vector2(0, -20), Vector2(300, 20), Vector2(300, 40), 10, [], STATION)
	_check(hit["hit"] and is_equal_approx(hit["velocity"].y, 40.0), "Collision response must preserve tangential velocity.")
	hit = Collision.resolve(Vector2(119, 0), Vector2(100, 0), Vector2(-19, 0), 10, [Vector3(150, 0, 20)], Rect2())
	_check(not hit["hit"], "An already separated body must be free to move away.")
	hit = Collision.resolve(Vector2(121, 0), Vector2(100, 0), Vector2(-21, 0), 10, [Vector3(150, 0, 20)], Rect2())
	_check(hit["hit"] and hit["velocity"] == Vector2(-21, 0), "An overlap correction must preserve outgoing velocity.")
	if failures.is_empty():
		print("FLIGHT COLLISION: %d checks passed." % checks)
		quit(0)
	else:
		for failure: String in failures:
			push_error(failure)
		print("FLIGHT COLLISION: %d of %d checks failed." % [failures.size(), checks])
		quit(1)


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures.append(message)
