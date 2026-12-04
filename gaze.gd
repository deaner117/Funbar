extends RefCounted
## Where a sitting character looks, casually: someone who comes near gets a look first, then
## her eyes wander (round the tub, at the other guests, the bartender, the view) and now and
## then come back to whoever's near. Each target is held for a few seconds. update() gives the
## point to look at (world); the character smooths its head toward it.

const RANGE := 4.5

## Who is near right now: key -> head position (world).
var near := {}
var _seen := {}        # keys that have had their first look
var _person: Variant = null
var _spot := Vector3.ZERO
var _hold := 0.0


## me: her head (world); ahead: the way her body faces (world, flat); people: [key, head];
## spots: other things worth a glance (world).
func update(delta: float, me: Vector3, ahead: Vector3, people: Array, spots: Array) -> Vector3:
	near.clear()
	for p: Array in people:
		if (p[1] as Vector3).distance_to(me) < RANGE:
			near[p[0]] = p[1]
	for k: Variant in _seen.keys():
		if not near.has(k):
			_seen.erase(k)
	_hold -= delta
	for k: Variant in near:
		if not _seen.has(k):
			_seen[k] = true
			_person = k
			_hold = randf_range(2.5, 4.0)
	if _person != null and not near.has(_person):
		_hold = 0.0
	if _hold <= 0.0:
		_pick(me, ahead, spots)
	if _person != null:
		return near[_person]
	return _spot


func _pick(me: Vector3, ahead: Vector3, spots: Array) -> void:
	_person = null
	var r := randf()
	if not near.is_empty() and r < 0.4:
		_person = near.keys()[randi() % near.size()]
		_hold = randf_range(2.0, 5.0)
		return
	_hold = randf_range(2.5, 6.0)
	if not spots.is_empty() and r < 0.7:
		_spot = spots[randi() % spots.size()]
		return
	# Somewhere out in front: off to the side, the water, the sky.
	var side := ahead.cross(Vector3.UP).normalized()
	_spot = me + ahead.normalized() * 3.0 + side * randf_range(-2.5, 2.5) + Vector3.UP * randf_range(-1.2, 1.0)
