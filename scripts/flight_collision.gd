extends RefCounted
class_name SunwakeFlightCollision

## Sweeps a circular module against static rocks and a conservatively expanded
## station rectangle. It prevents translation tunneling; curved rotational
## paths and detailed hull contact response are outside this small helper.
const EPSILON := 0.00001
const CONTACT_SKIN := 0.05
const RESTITUTION := 0.25


static func resolve(start: Vector2, end: Vector2, velocity: Vector2, radius: float, rocks: Array, station: Rect2) -> Dictionary:
	if not start.is_finite() or not end.is_finite() or not velocity.is_finite() or not is_finite(radius) or radius < 0.0:
		return {"position": start if start.is_finite() else Vector2.ZERO, "velocity": velocity if velocity.is_finite() else Vector2.ZERO, "hit": false, "normal": Vector2.ZERO, "fraction": 1.0}
	var nearest: Dictionary = {}
	for rock: Variant in rocks:
		if not rock is Vector3 or not rock.is_finite() or rock.z < 0.0:
			continue
		var contact := _circle_contact(start, end, Vector2(rock.x, rock.y), radius + rock.z)
		nearest = _earlier(nearest, contact, start)
	if station.position.is_finite() and station.size.is_finite() and station.has_area():
		nearest = _earlier(nearest, _box_contact(start, end, station.abs().grow(radius)), start)
	if nearest.is_empty():
		return {"position": end, "velocity": velocity, "hit": false, "normal": Vector2.ZERO, "fraction": 1.0}
	var normal: Vector2 = nearest["normal"]
	var approaching_speed := velocity.dot(normal)
	var result_velocity := velocity
	if approaching_speed < 0.0:
		# Preserve tangential motion; only reverse and damp the normal component.
		result_velocity -= normal * ((1.0 + RESTITUTION) * approaching_speed)
	nearest["velocity"] = result_velocity
	nearest["hit"] = true
	return nearest


static func _earlier(best: Dictionary, candidate: Dictionary, start: Vector2) -> Dictionary:
	if candidate.is_empty():
		return best
	if best.is_empty() or float(candidate["fraction"]) < float(best["fraction"]) - EPSILON:
		return candidate
	# When already inside several obstacles, resolve the deepest separation first.
	if is_equal_approx(float(candidate["fraction"]), 0.0) and is_equal_approx(float(best["fraction"]), 0.0):
		if (candidate["position"] as Vector2).distance_squared_to(start) > (best["position"] as Vector2).distance_squared_to(start):
			return candidate
	return best


static func _circle_contact(start: Vector2, end: Vector2, center: Vector2, radius: float) -> Dictionary:
	var movement := end - start
	var offset := start - center
	var distance := offset.length()
	var normal := offset / distance if distance > EPSILON else (-movement.normalized() if movement.length_squared() > EPSILON * EPSILON else Vector2.UP)
	if distance < radius - EPSILON:
		return {"fraction": 0.0, "position": center + normal * (radius + CONTACT_SKIN), "normal": normal}
	if distance <= radius + EPSILON:
		if movement.dot(normal) < -EPSILON:
			return {"fraction": 0.0, "position": center + normal * (radius + CONTACT_SKIN), "normal": normal}
		return {}
	var a := movement.length_squared()
	if a <= EPSILON * EPSILON:
		return {}
	var b := 2.0 * offset.dot(movement)
	var c := offset.length_squared() - radius * radius
	var discriminant := b * b - 4.0 * a * c
	if discriminant < 0.0:
		return {}
	var fraction := (-b - sqrt(discriminant)) / (2.0 * a)
	if fraction < 0.0 or fraction > 1.0:
		return {}
	var point := start + movement * fraction
	normal = (point - center).normalized()
	if movement.dot(normal) >= -EPSILON:
		return {}
	return {"fraction": fraction, "position": point + normal * CONTACT_SKIN, "normal": normal}


static func _box_contact(start: Vector2, end: Vector2, bounds: Rect2) -> Dictionary:
	var lower := bounds.position
	var upper := bounds.end
	var movement := end - start
	if start.x > lower.x and start.x < upper.x and start.y > lower.y and start.y < upper.y:
		var distances := [start.x - lower.x, upper.x - start.x, start.y - lower.y, upper.y - start.y]
		var side := distances.find(distances.min())
		var normal: Vector2 = [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN][side]
		return {"fraction": 0.0, "position": start + normal * (float(distances[side]) + CONTACT_SKIN), "normal": normal}
	var enter := -INF
	var leave := INF
	var entry_normal := Vector2.ZERO
	for axis in range(2):
		var origin: float = start[axis]
		var delta: float = movement[axis]
		var minimum: float = lower[axis]
		var maximum: float = upper[axis]
		if absf(delta) <= EPSILON:
			# A path along an edge never enters the rectangle and must not stick.
			if origin <= minimum or origin >= maximum:
				return {}
			continue
		var near_time := (minimum - origin) / delta
		var far_time := (maximum - origin) / delta
		var normal := Vector2.LEFT if axis == 0 else Vector2.UP
		if near_time > far_time:
			var swap := near_time
			near_time = far_time
			far_time = swap
			normal = -normal
		if near_time > enter:
			enter = near_time
			entry_normal = normal
		leave = minf(leave, far_time)
		if enter > leave:
			return {}
	if enter < 0.0 or enter > 1.0 or leave < 0.0 or movement.dot(entry_normal) >= -EPSILON:
		return {}
	return {"fraction": enter, "position": start + movement * enter + entry_normal * CONTACT_SKIN, "normal": entry_normal}
