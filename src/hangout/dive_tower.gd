extends RefCounted
## The diving tower at the pool's south end, over its deep end: a deck 6 ft up (LOW) with a
## springboard out over the water, and a platform 20 ft up (HIGH) beside and above it. A ladder
## climbs from the patio to the deck, and a second from the deck to the platform: you climb
## them hand over hand (main.climb_grab), and let go near the top to step on. All static, built
## into the mansion (merged with it); the ladders are grabbables.
##
##   (looking south, from the pool)      x 3.9   4.0       6.0       7.6
##                                               |         |=========|  HIGH (6.1 m)
##                                               |   ladder 2 #      |
##                                               |         #| pier   |
##                                       ladder 1 #========#=========|  LOW (1.83 m)
##                                                #  board (x 4.8, out to z 16.85)

const Kit := preload("res://src/core/kit.gd")

const LOW := 1.83          # 6 ft
const HIGH := 6.1          # 20 ft
## The deck (x, z): on the patio between the pool (z 19) and its railing (z 21).
const DECK := Rect2(4.0, 19.15, 3.6, 1.15)
## The platform up top (x, z), out over the water.
const TOP := Rect2(6.0, 17.6, 1.6, 2.7)
const PIER_Z := 19.9       # the pier holding the platform up: from here to the deck's back
## The springboard: its middle's x, its far end's z, its width, its top.
const BOARD_X := 4.8
const BOARD_END := 16.85
const BOARD_W := 0.5
const BOARD_TOP := LOW + 0.05   # (its underside 5 mm over the deck)
## Both ladders' rails are at z LADDER_Z +- LADDER_HALF, on the west side of what they climb.
const LADDER_Z := 19.7
const LADDER_HALF := 0.28
const RAIL_H := 1.0        # the railings' height over their floor
const OVER := 1.0          # how far the ladders' rails reach over the top, to hold on to


## A ladder you climb by hand: its rails and rungs (world segments) are what you grab.
class Ladder extends Node3D:
	var segs: Array = []      # [a, b] world points: rails and rungs
	var bottom := 0.0
	var top := 0.0            # the floor it climbs to
	var landing := Vector3.ZERO   # where you step off onto it, at the top

	func _init() -> void:
		add_to_group("grabbable")

	func grab_distance(p: Vector3) -> float:
		var best := INF
		for s: Array in segs:
			var a: Vector3 = s[0]
			var b: Vector3 = s[1]
			var t := clampf((p - a).dot(b - a) / maxf((b - a).length_squared(), 1e-6), 0.0, 1.0)
			best = minf(best, p.distance_to(a.lerp(b, t)))
		return best

	func on_grab(hand: Node) -> bool:
		var m := _main()
		return m != null and m.climb_grab(hand, self)

	func on_release(hand: Node) -> void:
		var m := _main()
		if m:
			m.climb_release(hand)

	func _main() -> Node:
		var n := get_parent()
		while n and not n.has_method("climb_grab"):
			n = n.get_parent()
		return n


## Builds the tower into root (the mansion, outdoors). Returns its two ladders, bottom first.
static func build(root: Node3D) -> Array:
	var concrete := Kit.tmat(Color("ebe6dc"), "plaster", 1.2, 0.9)
	var deck_mat := Kit.tmat(Color("5b8fb0"), "pavers", 2.5, 0.85)
	var board_mat := Kit.tmat(Color("2f7dc4"), "plaster", 6.0, 0.6)
	var steel := Kit.mat(Color(0.97, 0.97, 0.98), 0.2, 0.95)
	var blue := Kit.mat(Color("2f7dc4"), 0.6)
	# The deck: a concrete plinth with a blue non-slip slab on it, solid to the ground (nobody
	# walks under it).
	var dc := DECK.get_center()
	Kit.add_box(root, Vector3(DECK.size.x - 0.06, LOW - 0.125, DECK.size.y - 0.06), Vector3(dc.x, (LOW - 0.125) / 2.0, dc.y), concrete)
	Kit.add_rbox(root, Vector3(DECK.size.x, 0.12, DECK.size.y), Vector3(dc.x, LOW - 0.06, dc.y), deck_mat, 0.02)
	_box_col(root, Vector3(DECK.size.x, LOW, DECK.size.y), Vector3(dc.x, LOW / 2.0, dc.y), Kit.LAYER_STRUCTURE)
	Kit.add_stand(root, Vector3(DECK.size.x, 0.04, DECK.size.y), Vector3(dc.x, LOW, dc.y))
	# The pier at the deck's back, east, up to the platform; the platform's slab on it, its top
	# blue like the deck's.
	var pier := Rect2(TOP.position.x + 0.05, PIER_Z, TOP.size.x - 0.1, DECK.end.y - 0.05 - PIER_Z)
	var pc := pier.get_center()
	Kit.add_box(root, Vector3(pier.size.x, HIGH - 0.203 - LOW - 0.003, pier.size.y), Vector3(pc.x, (LOW + 0.003 + HIGH - 0.203) / 2.0, pc.y), concrete)
	_box_col(root, Vector3(pier.size.x, HIGH - LOW, pier.size.y), Vector3(pc.x, (LOW + HIGH) / 2.0, pc.y), Kit.LAYER_STRUCTURE)
	var tc := TOP.get_center()
	Kit.add_rbox(root, Vector3(TOP.size.x, 0.17, TOP.size.y), Vector3(tc.x, HIGH - 0.115, tc.y), concrete, 0.03)
	Kit.add_box(root, Vector3(TOP.size.x - 0.04, 0.026, TOP.size.y - 0.04), Vector3(tc.x, HIGH - 0.013, tc.y), deck_mat)
	_box_col(root, Vector3(TOP.size.x, 0.2, TOP.size.y), Vector3(tc.x, HIGH - 0.1, tc.y), Kit.LAYER_STRUCTURE)
	Kit.add_stand(root, Vector3(TOP.size.x, 0.04, TOP.size.y), Vector3(tc.x, HIGH, tc.y))
	# A blue stripe along the platform's front edge, and the heights on the pier and the plinth.
	Kit.add_box(root, Vector3(TOP.size.x + 0.004, 0.05, 0.02), Vector3(tc.x, HIGH - 0.1, TOP.position.y - 0.012), blue)
	Kit.add_label(root, "20 FT", 0.22, Vector3(pc.x, LOW + 1.2, PIER_Z - 0.005), PI, Color("2f7dc4"))
	Kit.add_label(root, "6 FT", 0.22, Vector3(dc.x + 0.8, LOW * 0.55, DECK.position.y + 0.025), PI, Color("2f7dc4"))
	# The springboard: from the deck's middle out over the water, on a little stand.
	var board_len := DECK.position.y + 0.55 - BOARD_END
	var bz := (BOARD_END + DECK.position.y + 0.55) / 2.0
	Kit.add_rbox(root, Vector3(BOARD_W, 0.045, board_len), Vector3(BOARD_X, BOARD_TOP - 0.0225, bz), board_mat, 0.015)
	Kit.add_stand(root, Vector3(BOARD_W, 0.04, board_len), Vector3(BOARD_X, BOARD_TOP, bz))
	# Railings: the deck's sides and back (open in front, over the water, and at the ladder),
	# the platform's sides and back (open in front). Their colliders are as high as the rails.
	var rails: Array = []
	_railing(root, rails, LOW, [
		[Vector3(DECK.position.x, 0, DECK.position.y + 0.1), Vector3(DECK.position.x, 0, LADDER_Z - 0.3)],
		[Vector3(DECK.position.x, 0, LADDER_Z + 0.3), Vector3(DECK.position.x, 0, DECK.end.y)],
		[Vector3(DECK.position.x, 0, DECK.end.y), Vector3(TOP.position.x, 0, DECK.end.y)],
		[Vector3(DECK.end.x, 0, DECK.position.y + 0.1), Vector3(DECK.end.x, 0, PIER_Z)]])
	_railing(root, rails, HIGH, [
		[Vector3(TOP.position.x, 0, TOP.position.y + 0.1), Vector3(TOP.position.x, 0, LADDER_Z - 0.3)],
		[Vector3(TOP.position.x, 0, LADDER_Z + 0.3), Vector3(TOP.position.x, 0, TOP.end.y)],
		[Vector3(TOP.position.x, 0, TOP.end.y), Vector3(TOP.end.x, 0, TOP.end.y)],
		[Vector3(TOP.end.x, 0, TOP.position.y + 0.1), Vector3(TOP.end.x, 0, TOP.end.y)]])
	var rm := MeshInstance3D.new()
	rm.mesh = Kit.tube_mesh(rails, 0.022, 8)
	rm.material_override = steel
	rm.layers = Kit.vis_layers
	root.add_child(rm)
	# The ladders.
	var low := _ladder(root, steel, DECK.position.x - 0.08, 0.0, LOW, Vector3(DECK.position.x + 0.45, LOW, LADDER_Z))
	var high := _ladder(root, steel, TOP.position.x - 0.08, LOW, HIGH, Vector3(TOP.position.x + 0.45, HIGH, LADDER_Z))
	return [low, high]


## A ladder at x (its rails' line) from floor `from` up to `to`, landing at `landing`: two
## rails that reach OVER past the top and bend over onto it, rungs every 0.3 m.
static func _ladder(root: Node3D, steel: Material, x: float, from: float, to: float, landing: Vector3) -> Ladder:
	var lad := Ladder.new()
	lad.bottom = from
	lad.top = to
	lad.landing = landing
	root.add_child(lad)
	for sz: float in [-LADDER_HALF, LADDER_HALF]:
		var z := LADDER_Z + sz
		var path := PackedVector3Array([Vector3(x, from, z), Vector3(x, to + OVER, z), Vector3(x + 0.38, to + OVER, z), Vector3(x + 0.38, to, z)])
		var m := MeshInstance3D.new()
		m.mesh = Kit.smooth_tube_mesh(path, 0.024, 0.16, 10)
		m.material_override = steel
		m.layers = Kit.vis_layers
		root.add_child(m)
		Kit.add_cylinder(root, 0.045, 0.012, Vector3(x, from + 0.009, z), steel, 0, -1.0, 12)
		Kit.add_cylinder(root, 0.045, 0.012, Vector3(x + 0.38, to + 0.009, z), steel, 0, -1.0, 12)
		lad.segs.append([Vector3(x, from, z), Vector3(x, to + OVER, z)])
		lad.segs.append([Vector3(x, to + OVER, z), Vector3(x + 0.38, to + OVER, z)])
		lad.segs.append([Vector3(x + 0.38, to + OVER, z), Vector3(x + 0.38, to, z)])
	var y := from + 0.3
	while y < to + OVER - 0.15:
		Kit.add_cylinder(root, 0.018, LADDER_HALF * 2.0, Vector3(x, y, LADDER_Z), steel, 0, -1.0, 8, Vector3(PI / 2, 0, 0))
		lad.segs.append([Vector3(x, y, LADDER_Z - LADDER_HALF), Vector3(x, y, LADDER_Z + LADDER_HALF)])
		y += 0.3
	return lad


## A railing at floor height y along each [from, to] (y ignored): posts, a handrail and a middle
## rail (into `paths`, one tube mesh for all), and a collider as high as the handrail.
static func _railing(root: Node3D, paths: Array, y: float, segs: Array) -> void:
	for s: Array in segs:
		var a: Vector3 = s[0] + Vector3(0, y, 0)
		var b: Vector3 = s[1] + Vector3(0, y, 0)
		var length := a.distance_to(b)
		var posts := maxi(1, int(ceil(length / 1.2)))
		for i in posts + 1:
			var p := a.lerp(b, float(i) / posts)
			paths.append(PackedVector3Array([p, p + Vector3(0, RAIL_H, 0)]))
		paths.append(PackedVector3Array([a + Vector3(0, RAIL_H, 0), b + Vector3(0, RAIL_H, 0)]))
		paths.append(PackedVector3Array([a + Vector3(0, RAIL_H / 2.0, 0), b + Vector3(0, RAIL_H / 2.0, 0)]))
		var along_x := absf(b.x - a.x) > absf(b.z - a.z)
		var size := Vector3(length, RAIL_H, 0.1) if along_x else Vector3(0.1, RAIL_H, length)
		_box_col(root, size, (a + b) / 2.0 + Vector3(0, RAIL_H / 2.0, 0), Kit.LAYER_STRUCTURE)


static func _box_col(root: Node3D, size: Vector3, pos: Vector3, layer: int) -> void:
	var b := StaticBody3D.new()
	b.collision_layer = layer
	b.collision_mask = 0
	b.position = pos
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	b.add_child(cs)
	root.add_child(b)
