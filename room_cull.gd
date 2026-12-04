extends Node
## Stops this headset drawing what's inside the house when it can't be seen. The house's windows
## are opaque, so you see into a room only through doorways: the Grand Hall has one out to the
## patio and one into each of the other rooms (Game Room, Gym, Lounge), and those rooms have no
## other way in. So from outside you see the hall only through the back doorway, and a side room
## only through two doorways in line (the back doorway, then the hall's into that room); from the
## Gym you see the Lounge only through the Gym's doorway and the Lounge's; and so on. That is a
## wedge of angles from your head, often none at all. Anything in a room outside its wedge is
## hidden. The outdoors is always drawn.
##
## Hiding sets a mesh, label or particle system's `layers` to 0 (the camera draws nothing on no
## layers), so it changes nothing else: scripts, physics and syncing carry on, and `visible`
## stays the game's to use. Lights are never hidden: they have no shadows, so a room's lights
## shine a little through the walls into the next room, and hiding one would change its look.
## Things you can pick up are never hidden, and visuals made after setup() are left alone.

const Mansion := preload("res://mansion.gd")
const Bartender := preload("res://bartender.gd")

## Each doorway counts as this much wider on both sides: two eyes, and head movement between
## checks.
const MARGIN := 0.25
## Re-check after the head moves this far across the floor (well inside MARGIN).
const MOVE := 0.08
## How far a unit's footprint is grown, for things that move a little (a puck, a ball in a machine).
const GROW := 0.4
## A visual belongs to a room only if it lies within the room's floor grown by this much (walls
## and trim stick out a little). One that reaches further, like a lawn strip running from the
## yard under the house, or a mesh spanning several rooms, is never hidden: sorting it by its
## centre once hid the lawn north of the hot tub deck whenever the games room was out of view.
const SPILL := 0.5
const FULL := Vector2(-PI, PI)

var main: Node
## Visuals hidden right now (the stats line and the test read it).
var hidden_count := 0
## Off shows everything (for comparing frame rates with --bench).
var enabled := true:
	set(on):
		enabled = on
		_eye = Vector2(INF, INF)
		if not on:
			refresh(Vector2.ZERO, false)

var _out_door: Array   # the hall's back doorway, out to the patio: [end, end]
## One per room, the hall first: [name, rect: Rect2, door into the hall: [end, end] (none for
## the hall), units: Array]. A unit is [nodes: Array, saved layers: PackedInt32Array, footprint
## corners: PackedVector2Array, shown: bool].
var _rooms: Array = []
var _eye := Vector2(INF, INF)
var _d := Vector2.ZERO   # the direction the angles are measured from


## Sorts the visuals under mansion and the game modules into rooms. Call it once everything is
## built.
func setup(mansion: Node3D, modules: Dictionary) -> void:
	var hall: Rect2 = mansion.rooms["Grand Hall"]
	var c := hall.get_center()
	var h: float = Mansion.DOOR_W / 2.0 + MARGIN
	_out_door = [Vector2(c.x - h, hall.end.y), Vector2(c.x + h, hall.end.y)]
	_rooms.append(["Grand Hall", hall, [], []])
	_rooms.append(["Game Room", mansion.rooms["Game Room"], [Vector2(c.x - h, hall.position.y), Vector2(c.x + h, hall.position.y)], []])
	_rooms.append(["Gym", mansion.rooms["Gym"], [Vector2(hall.end.x, c.y - h), Vector2(hall.end.x, c.y + h)], []])
	_rooms.append(["Lounge", mansion.rooms["Lounge"], [Vector2(hall.position.x, c.y - h), Vector2(hall.position.x, c.y + h)], []])
	# The mansion's own visuals and the props stand still and spread across rooms: one unit each.
	_collect(mansion, true, GROW)
	for k: String in modules:
		var m: Node = modules[k]
		if k in ["pr", "fu"]:
			_collect(m, true, GROW)
		else:
			# A game is one unit per room, so its pieces show or hide together. A bartender walks
			# up and down her bar.
			_collect(m, false, absf((m as Bartender).walk.y) + GROW if m is Bartender else GROW)


func _collect(root: Node, per_node: bool, grow: float) -> void:
	var groups := {}   # room index -> [nodes, footprint Rect2]
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n.is_in_group("grabbable"):
			continue
		for ch in n.get_children():
			stack.append(ch)
		var vi := n as GeometryInstance3D
		if vi == null or vi.layers == 0:
			continue
		var box := vi.global_transform * vi.get_aabb()
		var at := box.get_center()
		var ri := _room_index(Vector2(at.x, at.z))
		if ri < 0:
			continue
		var foot := Rect2(box.position.x, box.position.z, box.size.x, box.size.z)
		if not (_rooms[ri][1] as Rect2).grow(SPILL).encloses(foot):
			continue
		if per_node:
			_add_unit(ri, [vi], foot.grow(grow))
		elif groups.has(ri):
			groups[ri][0].append(vi)
			groups[ri][1] = (groups[ri][1] as Rect2).merge(foot)
		else:
			groups[ri] = [[vi], foot]
	for ri: int in groups:
		_add_unit(ri, groups[ri][0], (groups[ri][1] as Rect2).grow(grow))


func _add_unit(ri: int, nodes: Array, r: Rect2) -> void:
	var saved := PackedInt32Array()
	for vi: GeometryInstance3D in nodes:
		saved.append(vi.layers)
	var corners := PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])
	_rooms[ri][3].append([nodes, saved, corners, true])


## Which room (index in _rooms) a floor point is in; -1 outside.
func _room_index(p: Vector2) -> int:
	for i in _rooms.size():
		if (_rooms[i][1] as Rect2).has_point(p):
			return i
	return -1


func _process(_delta: float) -> void:
	if main == null or main.camera == null or not enabled:
		return
	var p := Vector2(main.camera.global_position.x, main.camera.global_position.z)
	if p.distance_to(_eye) >= MOVE:
		refresh(p)


## Shows and hides for an eye at p (x, z on the floor plan); cull false shows everything.
func refresh(p: Vector2, cull := true) -> void:
	_eye = p
	var mine := _room_index(p)
	hidden_count = 0
	for i in _rooms.size():
		var room: Array = _rooms[i]
		# The doorways between the eye and this room, nearest first.
		var doors: Array = []
		if i != mine:
			if mine != 0:
				doors.append(_out_door if mine < 0 else _rooms[mine][2])
			if i != 0:
				doors.append(room[2])
		var wedge := _wedge(p, doors) if cull else FULL
		# The wedge's edges, for a quick test of each unit.
		var lo := _d.rotated(wedge.x)
		var hi := _d.rotated(wedge.y)
		for u: Array in room[3]:
			var show := wedge == FULL or (wedge.x <= wedge.y and _in_wedge(p, u[2], lo, hi))
			if show != u[3]:
				u[3] = show
				var nodes: Array = u[0]
				var saved: PackedInt32Array = u[1]
				for j in nodes.size():
					if is_instance_valid(nodes[j]):
						(nodes[j] as GeometryInstance3D).layers = saved[j] if show else 0
			if not show:
				hidden_count += (u[0] as Array).size()


## The angles (from _d) at which an eye at p sees through all the doorways; empty if x > y.
func _wedge(p: Vector2, doors: Array) -> Vector2:
	var live: Array = []
	for door: Array in doors:
		# Standing in a doorway: it doesn't narrow the view.
		if Geometry2D.get_closest_point_to_segment(p, door[0], door[1]).distance_to(p) >= MARGIN:
			live.append(door)
	if live.is_empty():
		return FULL
	_d = ((live[0][0] + live[0][1]) / 2.0 - p).normalized()
	var w := FULL
	for door: Array in live:
		var s := _span(p, PackedVector2Array([door[0], door[1]]))
		w = Vector2(maxf(w.x, s.x), minf(w.y, s.y))
	return w


## The smallest and largest angle (from _d) of the points, seen from p. A point behind the eye
## makes it the whole circle, which errs on the side of showing.
func _span(p: Vector2, pts: PackedVector2Array) -> Vector2:
	var lo := INF
	var hi := -INF
	for q in pts:
		var v := q - p
		if _d.dot(v) <= 0.0:
			return FULL
		var ang := atan2(_d.cross(v), _d.dot(v))
		lo = minf(lo, ang)
		hi = maxf(hi, ang)
	return Vector2(lo, hi)


## Whether a footprint (its corners) overlaps the wedge between the directions lo and hi (lo to
## hi anticlockwise, under 180 degrees): it does unless every corner is clockwise of lo or every
## corner is anticlockwise of hi. A corner behind the eye counts as overlapping.
func _in_wedge(p: Vector2, corners: PackedVector2Array, lo: Vector2, hi: Vector2) -> bool:
	var past_lo := false
	var before_hi := false
	for c in corners:
		var v := c - p
		if _d.dot(v) <= 0.0:
			return true
		if lo.cross(v) >= 0.0:
			past_lo = true
		if v.cross(hi) >= 0.0:
			before_hi = true
	return past_lo and before_hi
