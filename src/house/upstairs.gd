extends RefCounted
## The way upstairs: a round stone stair tower behind the secret room (entered through a little
## temple front in the room's back wall), a spiral stair up it, and a hallway at the balcony's
## height that runs south over the secret room and the lounge, then east above the Grand Hall to
## the arch over the patio door and out onto the balcony. Built in code like the rest of the
## mansion (mansion.gd calls build_inside() and build_balcony()), so it's all merged and culled
## with it.
##
## There is only one floor everywhere else, so climbing is done the hot tub's way: floor_at()
## says how high the floor is under you, and main lifts you (and your body, so the walls up here
## stop you) to it. On the spiral the same spot has a step on every turn, so it picks the one
## nearest the height you're at: walking round, you only ever move to the next bit of the ramp.
## The treads are drawn as steps; the floor under you is a smooth ramp through their middles.
##
## Up here is lit only by its own lights (Kit.VIS_UPPER): the rooms below have big lights that
## would shine up through the floor. The hallway is a room for room_cull.gd that you see into
## through the tower's top doorway, or from outdoors through the arch.

const Kit := preload("res://src/core/kit.gd")
const Facade := preload("res://src/house/facade.gd")

const TOP := Facade.BALCONY_Y              # the upstairs floor (hallway, landing, balcony)
const CEIL := TOP + 3.0                    # the hallway's ceiling
## The axis sits so the wall's inner face at the doorways is where it always was (z -17.3).
const TOWER := Vector2(-17.5, -19.7)       # the stair's axis (x, z)
const R_IN := 2.4                          # the tower wall's inner face
const R_OUT := 2.6
const NEWEL := 0.3                         # the column up the middle
const STEPS := 34
## Angles are round the axis from +x toward +z (south is PI / 2). The first step starts at
## PHI0 and the stair turns that way (clockwise seen from above) for SPAN to the top, ending at
## 60 degrees, short of the doorway over the one you came in by.
const PHI0 := 1.9547688                    # 112 degrees
const SPAN := 11.6587994                   # 668 degrees: 1.86 turns, 3.3 m a turn
const STEP_A := SPAN / STEPS
const RISE := TOP / STEPS                  # each step's rise (18.2 cm)
const PHI1 := PHI0 + SPAN
## The first SOLID steps go down to the floor (there's no room under them); the landing at the
## bottom is the rest of that turn.
const SOLID := 12
const LAND0 := TAU - SOLID * STEP_A
## The landing at the top runs this far round (100 degrees), past the doorway to a rail over
## the stairwell.
const LAND1 := 1.7453293
## Both doorways face south, into the secret room and onto the hallway: half their angle.
const DOOR_A := PI / 2.0
const DOOR_HALF := 0.2312215               # 1.1 m wide at the wall's inner face
const DOOR_UP := 2.4
## The secret room's back wall opening (x, width, height), for mansion._room.
const ROOM_DOOR := Vector3(-17.5, 1.1, 2.4)
## The hallway, inside its walls: the run south (A), then east to the arch (B).
const RUN_A := Rect2(-18.7, -17.5, 2.4, 22.1)
const RUN_B := Rect2(-18.7, 4.6, 20.1, 2.38)
const SOUTH_Z := 6.98                      # the hallway's south wall's face (to 7.015)
## The arch through the walls behind the facade's: a hair wider than the facade's, so its own
## jambs hide these.
const ARCH_HW := 1.01
const ARCH_SPRING := 7.55
## The hallway's footprint with its walls, for the culling and for room_at, and the part of it
## that runs east to the arch (with the corner and the north wall), a room of its own there.
const HALL_RECT := Rect2(-18.95, -17.65, 20.6, 24.665)
const EAST_RECT := Rect2(-18.95, 4.35, 20.6, 2.665)
const TOWER_RECT := Rect2(-20.25, -22.45, 5.5, 5.45)
## The balcony's floor inside its railing, and the arch from the hallway (x, z).
const BALCONY_RECT := Rect2(-2.05, 6.9, 4.1, Facade.Z_IN + Facade.BALCONY_D - 0.2 - 6.9)
## The railing's height (its handrail's top over the floor): its colliders stop that high, so
## you can jump over it, or onto it.
const RAIL_H := 0.84
## Where the chairs and the hookah stand on the balcony. The chairs face south (the cornhole),
## each turned CHAIRS_TURN in toward the other.
const CHAIRS_X := 0.8
const CHAIRS_Z := 8.85
const CHAIRS_TURN := PI / 6.0           # 30 degrees each, 60 between them
const HOOKAH := Vector3(0, TOP, 9.2)
## The chairs' backs follow an arc of this radius seen from above.
const BACK_R := 0.9

static var _planks := {}   # plank_mesh's cache
## The sky panel set into the hallway's east end wall (face at x 1.4), just past the arch: the
## niche's middle on that face (z, height over the floor), its half width and height, and how
## deep it goes. The board (sky.gd) stands 2 mm off the niche's back.
const SKY_NICHE := Vector2(5.95, 1.3)
const SKY_NICHE_HALF := Vector2(0.47, 0.38)
const SKY_NICHE_BACK := 1.5
const SKY_PANEL := [Vector3(SKY_NICHE_BACK - 0.052, TOP + 1.3, 5.95), -PI / 2.0]   # an anchor, facing west


## How high the floor is at p (x, z) for someone whose feet are at `cur` now.
static func floor_at(p: Vector2, cur: float) -> float:
	var v := p - TOWER
	if v.length() < R_IN + 0.05:
		# The turn of the stair you're on: the highest at most a little above your feet (so a
		# jump, or a fall down the stairwell, never lands you on the turn overhead), else the
		# lowest.
		var lo := PHI0 - LAND0
		var hi := PHI1 + LAND1
		var u := lo + fposmod(atan2(v.y, v.x) - lo, TAU)
		var best := -INF
		var lowest := INF
		while u <= hi:
			var h := ramp(u)
			lowest = minf(lowest, h)
			if h <= cur + 0.3:
				best = maxf(best, h)
			u += TAU
		return best if best > -INF else lowest
	# Up here the walls and rails keep you on the upstairs floor (but jump the balcony's railing
	# and there's nothing under you but the patio); below, it's the ground.
	return TOP if cur > TOP * 0.5 and over_upper(p) else 0.0


## Whether a point (x, z) is over the upstairs floor out of the tower: the hallway or the balcony
## (inside its railing; on top of the railing you stand on the railing's own collider).
static func over_upper(p: Vector2) -> bool:
	return in_hall(p) or BALCONY_RECT.has_point(p)


## The floor's height at angle u (unwrapped) round the stair: a smooth slope through the middle
## of each step, so walking up is an even climb. (Stepping up at each tread's edge, the hot
## tub's way, was tried and felt jarring on the headset.) The handrail follows it too.
static func ramp(u: float) -> float:
	return clampf((u - PHI0 + STEP_A / 2.0) / SPAN * TOP, 0.0, TOP)


## Whether a point (x, z) is over the hallway's floor (with its walls).
static func in_hall(p: Vector2) -> bool:
	return RUN_A.grow(0.25).has_point(p) or (RUN_B.grow(0.25).has_point(p) and p.y < 7.017)


static func _dir(a: float) -> Vector2:
	return Vector2(cos(a), sin(a))


## An annular sector round the tower's axis (x, z points), radius r0 to r1, angle a0 to a1.
static func _sector(r0: float, r1: float, a0: float, a1: float, segs: int) -> PackedVector2Array:
	var p := PackedVector2Array()
	for k in segs + 1:
		p.append(TOWER + _dir(lerpf(a0, a1, float(k) / segs)) * r1)
	for k in range(segs, -1, -1):
		p.append(TOWER + _dir(lerpf(a0, a1, float(k) / segs)) * r0)
	return p


## A wall in the x-y plane from x0 to x1, y0 to y1 (z0 to z1 thick), with the arch cut through
## it at x = 0 from y0 up. Two pieces: everything but the right-hand strip, then that strip
## (1 cm into the first, its top 4 mm lower, so they share no faces).
static func arch_wall(root: Node3D, x0: float, x1: float, y0: float, y1: float, z0: float, z1: float, m: Material) -> void:
	var p := PackedVector2Array([Vector2(x0, y0), Vector2(-ARCH_HW, y0), Vector2(-ARCH_HW, ARCH_SPRING)])
	for k in range(1, 20):
		var t := PI - PI * k / 20.0
		p.append(Vector2(cos(t), sin(t)) * ARCH_HW + Vector2(0, ARCH_SPRING))
	p.append_array([Vector2(ARCH_HW, ARCH_SPRING), Vector2(ARCH_HW, y1), Vector2(x0, y1)])
	Facade._slab(root, p, z0, z1, m)
	Facade._slab(root, PackedVector2Array([Vector2(ARCH_HW - 0.01, y0), Vector2(x1, y0), Vector2(x1, y1 - 0.004),
		Vector2(ARCH_HW - 0.01, y1 - 0.004)]), z0, z1, m)


## A box from x0 to x1, z0 to z1, y0 to y1.
static func _slab_box(m: Node, x0: float, x1: float, z0: float, z1: float, y0: float, y1: float, mat: Material, layer := 0) -> Node3D:
	return Kit.add_box(m, Vector3(x1 - x0, y1 - y0, z1 - z0), Vector3((x0 + x1) / 2.0, (y0 + y1) / 2.0, (z0 + z1) / 2.0), mat, layer)


## An invisible box that stops the player's body (turned by yaw round y).
static func _blocker(root: Node3D, size: Vector3, pos: Vector3, yaw := 0.0, layer := Kit.LAYER_STRUCTURE) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = layer
	body.collision_mask = 0
	body.position = pos
	body.rotation.y = yaw
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	body.add_child(cs)
	root.add_child(body)


## A box lying along a radius of the tower at angle a, from r0 to r1 (a rail, a stop).
static func _radial_box(root: Node3D, a: float, r0: float, r1: float, y: float, h: float, thick: float, m: Material) -> void:
	var c := TOWER + _dir(a) * (r0 + r1) / 2.0
	Kit.add_box(root, Vector3(r1 - r0, h, thick), Vector3(c.x, y, c.y), m, 0, Vector3(0, -a, 0))


# ---------------------------------------------------------------- inside

## The temple front in the secret room, the tower and the hallway.
static func build_inside(m) -> void:
	Facade.materials()
	_temple_front(m)
	var before := Kit.vis_layers
	Kit.vis_layers = Kit.VIS_UPPER
	_tower(m)
	_hall(m)
	Kit.vis_layers = before


## A little Greek temple front round the doorway in the secret room's back wall (whose inner
## face is at z = -16.8): two fluted Ionic columns on plinths, an entablature and a pediment.
static func _temple_front(m) -> void:
	var before := Kit.vis_layers
	Kit.vis_layers = Kit.VIS_SECRET
	var marble := Facade.marble
	var face := -16.8
	var x := ROOM_DOOR.x
	var hw := ROOM_DOOR.y / 2.0
	# The passage through to the tower: jambs and a head from inside the tower's wall to 5 mm
	# short of the room's face (and 5 mm inside its opening), so they share no faces with the
	# wall; the casing hides the joint.
	var dz0 := -17.45
	var dz1 := face - 0.005
	for s: float in [-1.0, 1.0]:
		m._s(Kit.add_box(m, Vector3(0.15, DOOR_UP - 0.005, dz1 - dz0), Vector3(x + s * (hw - 0.005 + 0.075), (DOOR_UP - 0.005) / 2.0, (dz1 + dz0) / 2.0), marble))
	m._s(Kit.add_box(m, Vector3(ROOM_DOOR.y + 0.3, 0.1, dz1 - dz0), Vector3(x, DOOR_UP - 0.005 + 0.05, (dz1 + dz0) / 2.0), marble))
	# A plain moulded casing round the opening on the room's side, reaching 3 mm past the jambs,
	# 7 cm deep: over the ends of the room's skirting, panelling and chair rail (which stands 6 cm
	# out; at 5 cm its end showed across the casing).
	for s: float in [-1.0, 1.0]:
		Kit.add_box(m, Vector3(0.128, DOOR_UP + 0.07, 0.07), Vector3(x + s * (hw + 0.056), (DOOR_UP + 0.07) / 2.0 + 0.003, face + 0.035), marble)
	Kit.add_box(m, Vector3(ROOM_DOOR.y + 0.36, 0.12, 0.07), Vector3(x, DOOR_UP + 0.14, face + 0.035), marble)
	# The columns, 28 cm out from the wall.
	var cz := face + 0.28
	for s: float in [-1.0, 1.0]:
		var c := Vector3(x + s * 0.92, 0, cz)
		Kit.add_box(m, Vector3(0.36, 0.3, 0.36), c + Vector3(0, 0.153, 0), marble)
		Kit.add_lathe(m, PackedVector2Array([Vector2(0, 0.303), Vector2(0.16, 0.303), Vector2(0.165, 0.33),
			Vector2(0.15, 0.355), Vector2(0.135, 0.37), Vector2(0, 0.37)]), c, marble, 24)
		var shaft := MeshInstance3D.new()
		shaft.mesh = Facade._shaft_mesh(0.13, 0.112, 2.08)
		shaft.material_override = marble
		shaft.layers = Kit.vis_layers
		shaft.position = c + Vector3(0, 0.36, 0)
		m.add_child(shaft)
		Kit.add_lathe(m, PackedVector2Array([Vector2(0, 2.43), Vector2(0.125, 2.43), Vector2(0.135, 2.45), Vector2(0, 2.45)]), c, marble, 24)
		# Ionic scrolls: a cushion with a roll either side, under a square abacus.
		Kit.add_box(m, Vector3(0.3, 0.05, 0.22), c + Vector3(0, 2.475, 0), marble)
		for k: float in [-1.0, 1.0]:
			Kit.add_cylinder(m, 0.05, 0.24, c + Vector3(k * 0.12, 2.47, 0), marble, 0, -1.0, 14, Vector3(PI / 2, 0, 0))
			Kit.add_cylinder(m, 0.018, 0.26, c + Vector3(k * 0.12, 2.47, 0), Facade.accent, 0, -1.0, 8, Vector3(PI / 2, 0, 0))
		Kit.add_box(m, Vector3(0.34, 0.05, 0.34), c + Vector3(0, 2.535, 0), marble)
	# The entablature, from the wall out past the columns: architrave, a blue frieze, cornice.
	var ent_d := 0.5
	var ez := face + ent_d / 2.0 + 0.002
	Kit.add_box(m, Vector3(2.3, 0.14, ent_d), Vector3(x, 2.63, ez), marble)
	Kit.add_box(m, Vector3(2.26, 0.16, ent_d - 0.04), Vector3(x, 2.78, ez - 0.02), Facade.accent)
	Kit.add_box(m, Vector3(2.44, 0.1, ent_d + 0.06), Vector3(x, 2.91, ez + 0.03), marble)
	# The pediment: a low triangle with a raking cornice along its two sloping sides: one chevron,
	# 7 cm thick, mitred at the apex (two boxes crossed there and stuck out over the peak).
	var base := 2.96
	var apex := 3.38
	var half := 1.2
	Facade._slab(m, PackedVector2Array([Vector2(x - half, base), Vector2(x + half, base), Vector2(x, apex)]), face + 0.002, face + 0.44, Facade.accent)
	var slope := atan2(apex - base, half)
	var k := (apex - base) / half
	var hv := 0.035 / cos(slope)   # (half its thickness, upright)
	var ends := half + 0.06 * cos(slope)   # (6 cm past the triangle's corners, along the slope)
	var y_end := base + (half - ends) * k + 0.04
	var y_top := apex + 0.04
	Facade._slab(m, PackedVector2Array([Vector2(x - ends, y_end - hv), Vector2(x, y_top - hv), Vector2(x + ends, y_end - hv),
		Vector2(x + ends, y_end + hv), Vector2(x, y_top + hv), Vector2(x - ends, y_end + hv)]), face + 0.002, face + 0.5, marble)
	Kit.vis_layers = before


static func _tower(m) -> void:
	var stone := Kit.tmat(Color("d6c9b0"), "ashlar", 0.5, 0.85)
	var marble := Kit.tmat(Color("eee8dc"), "plaster", 0.6, 0.55)
	var brass := Kit.mat(Color(0.75, 0.6, 0.3), 0.3, 0.85)
	var c3 := Vector3(TOWER.x, 0, TOWER.y)
	# Floor and ceiling discs (3 mm under the room's floor where they meet at the door).
	var disc := PackedVector2Array()
	for k in 48:
		disc.append(TOWER + _dir(TAU * k / 48.0) * (R_OUT + 0.15))
	m._s(Kit.add_prism(m, disc, -0.1, -0.003, stone, Kit.LAYER_FURNITURE))
	m._s(Kit.add_prism(m, disc, CEIL + 0.05, CEIL + 0.15, Kit.mat(Color("e9e2d4"), 0.9), Kit.LAYER_STRUCTURE))   # (a collider: a jump stops under it)
	# The wall: all the way round but the doorways, and the stone over each.
	var a0 := DOOR_A + DOOR_HALF
	m._s(Kit.add_prism(m, _sector(R_IN, R_OUT, a0, a0 + TAU - 2.0 * DOOR_HALF, 72), -0.05, CEIL + 0.14, stone, Kit.LAYER_STRUCTURE))
	var over := _sector(R_IN, R_OUT, DOOR_A - DOOR_HALF - 0.01, DOOR_A + DOOR_HALF + 0.01, 6)
	m._s(Kit.add_prism(m, over, DOOR_UP, TOP - 0.006, stone, Kit.LAYER_STRUCTURE))
	m._s(Kit.add_prism(m, over, TOP + DOOR_UP, CEIL + 0.135, stone, Kit.LAYER_STRUCTURE))
	# The newel up the middle.
	m._s(Kit.add_cylinder(m, NEWEL, CEIL + 0.1, c3 + Vector3(0, (CEIL + 0.1) / 2.0, 0), marble, Kit.LAYER_STRUCTURE, -1.0, 20))
	# The treads, each a wedge from the newel into the wall, a hair wider than its share so
	# neighbours overlap instead of sharing faces. The first turn's go down to the floor.
	for i in STEPS:
		var s0 := PHI0 + i * STEP_A - 0.004
		var top := (i + 1) * RISE
		m._s(Kit.add_prism(m, _sector(0.12, R_IN + 0.1, s0, s0 + STEP_A + 0.008, 4), -0.02 if i < SOLID else top - 0.3, top, marble, Kit.LAYER_FURNITURE))
	# The landing at the top, 3 mm under the hallway's floor (they overlap at the doorway).
	m._s(Kit.add_prism(m, _sector(0.12, R_IN + 0.18, PHI1 - 0.01, PHI1 + LAND1, 24), TOP - 0.25, TOP - 0.003, marble, Kit.LAYER_FURNITURE))
	# A rail along the landing's edge over the stairwell, and a stop at the bottom where the
	# solid steps meet the landing there (so nobody walks in under the stair).
	var ra := PHI1 + LAND1 - 0.03
	for r: float in [0.8, 1.35, 1.9]:
		var q := TOWER + _dir(ra) * r
		Kit.add_cylinder(m, 0.022, 0.9, Vector3(q.x, TOP + 0.45, q.y), brass, 0, -1.0, 8)
	_radial_box(m, ra, NEWEL - 0.01, R_IN + 0.02, TOP + 0.93, 0.06, 0.07, brass)
	_radial_box(m, ra, NEWEL - 0.01, R_IN + 0.02, TOP + 0.45, 0.03, 0.03, brass)
	var mid_r := (NEWEL + R_IN) / 2.0
	var stop := TOWER + _dir(ra) * mid_r
	_blocker(m, Vector3(R_IN - NEWEL + 0.1, 1.2, 0.12), Vector3(stop.x, TOP + 0.6, stop.y), -ra)
	var b0 := PHI0 + SOLID * STEP_A
	var low := TOWER + _dir(b0) * mid_r
	_blocker(m, Vector3(R_IN - NEWEL + 0.1, 2.0, 0.12), Vector3(low.x, 1.0, low.y), -b0)
	# A brass handrail along the wall, 90 cm over the ramp, on brackets.
	var path := PackedVector3Array()
	var u := PHI0 - 0.1   # (any earlier and it would cross the doorway)
	while u < PHI1 + 0.15:
		var q := TOWER + _dir(u) * (R_IN - 0.12)
		path.append(Vector3(q.x, ramp(u) + 0.9, q.y))
		u += 0.06
	var rail := MeshInstance3D.new()
	rail.mesh = Kit.tube_mesh([path], 0.022, 8)
	rail.material_override = brass
	rail.layers = Kit.vis_layers
	m.add_child(rail)
	for k in range(0, STEPS + 1, 3):
		var a := PHI0 + k * STEP_A
		var q := TOWER + _dir(a) * (R_IN - 0.06)
		Kit.add_cylinder(m, 0.012, 0.13, Vector3(q.x, ramp(a) + 0.9, q.y), brass, 0, -1.0, 6, Vector3(0, -a, -PI / 2))
	# Two wall lamps and their lights, one low by the bottom door, one high over the stairwell.
	for l: Array in [[0.9, 2.2], [3.9, 7.6]]:
		var q := TOWER + _dir(l[0]) * (R_IN - 0.04)
		var at := Vector3(q.x, l[1], q.y)
		Kit.add_box(m, Vector3(0.05, 0.22, 0.12), at, brass, 0, Vector3(0, -float(l[0]), 0))
		var bulb := TOWER + _dir(l[0]) * (R_IN - 0.16)
		Kit.add_sphere(m, 0.06, Vector3(bulb.x, l[1] + 0.05, bulb.y), Kit.mat(Color(1.0, 0.85, 0.6), 0.5, 0.0, 3.0), 0, 12)
		var glow := TOWER + _dir(l[0]) * (R_IN - 0.9)
		var o := Kit.omni(m, Vector3(glow.x, l[1] + 0.2, glow.y), Color(1.0, 0.82, 0.6), 1.0, 6.5)
		o.light_cull_mask = Kit.VIS_UPPER


static func _hall(m) -> void:
	var plaster := Kit.tmat(Color("ece2cf"), "plaster", 0.5, 0.9)
	var ceiling := Kit.mat(Color("f2ede4"), 0.9)
	var floor_m := Kit.tmat(Color("6b4630"), "planks", 0.5, 0.45)
	var wood := Kit.mat(Color("3a2416"), 0.45)
	var runner := Kit.tmat(Color("7a1f2b"), "carpet", 1.0, 0.95)
	var brass := Kit.mat(Color(0.75, 0.6, 0.3), 0.3, 0.85)
	# Floor, ceiling and runner: one piece for each run (they're culled apart), the run south's
	# 2 mm lower or higher where they overlap at the corner. The floor is 5 mm over the Grand
	# Hall's ceiling and goes under the arch. Both stop 5 mm short of the walls' outer faces.
	m._s(_slab_box(m, -18.895, -16.105, -17.5, 4.55, TOP - 0.097, TOP - 0.002, floor_m, Kit.LAYER_FURNITURE))
	m._s(_slab_box(m, -18.895, 1.595, 4.405, 7.09, TOP - 0.095, TOP, floor_m, Kit.LAYER_FURNITURE))
	m._s(_slab_box(m, -18.895, -16.105, -17.5, 4.55, CEIL + 0.002, CEIL + 0.098, ceiling, Kit.LAYER_STRUCTURE))   # (colliders: a jump stops under them)
	m._s(_slab_box(m, -18.895, 1.595, 4.405, 7.09, CEIL, CEIL + 0.1, ceiling, Kit.LAYER_STRUCTURE))
	_slab_box(m, -18.1, -16.9, -17.0, 5.25, TOP - 0.006, TOP + 0.01, runner)
	_slab_box(m, -18.1, 0.8, 5.2, 6.4, TOP - 0.005, TOP + 0.012, runner)
	# Walls (overlapping at the corners; ends tucked into the tower's wall and the south wall).
	var y0 := TOP - 0.01
	var y1 := CEIL + 0.05
	var walls := [
		[Vector2(-18.9, -17.6), Vector2(-18.7, 7.0)],   # west
		[Vector2(-16.3, -17.6), Vector2(-16.1, 4.5)],   # east of the run south
		[Vector2(-16.2, 4.4), Vector2(1.6, 4.6)],       # north of the run east
	]
	for w: Array in walls:
		var a: Vector2 = w[0]
		var b: Vector2 = w[1]
		m._s(Kit.add_box(m, Vector3(b.x - a.x, y1 - y0, b.y - a.y), Vector3((a.x + b.x) / 2.0, (y0 + y1) / 2.0, (a.y + b.y) / 2.0), plaster, Kit.LAYER_STRUCTURE))
	# The east end wall (x 1.4 to 1.6, z 4.5 to 7.0), with the sky panel's niche in it: below it,
	# above it, either side of it and behind it, each piece meeting the next edge to edge.
	var nz0 := SKY_NICHE.x - SKY_NICHE_HALF.x
	var nz1 := SKY_NICHE.x + SKY_NICHE_HALF.x
	var ny0 := TOP + SKY_NICHE.y - SKY_NICHE_HALF.y
	var ny1 := TOP + SKY_NICHE.y + SKY_NICHE_HALF.y
	for piece: Array in [[1.4, 4.5, 7.0, y0, ny0], [1.4, 4.5, 7.0, ny1, y1], [1.4, 4.5, nz0, ny0, ny1], [1.4, nz1, 7.0, ny0, ny1],
			[SKY_NICHE_BACK, nz0, nz1, ny0, ny1]]:
		m._s(_slab_box(m, piece[0], 1.6, piece[1], piece[2], piece[3], piece[4], plaster, Kit.LAYER_STRUCTURE))
	# A wooden casing round the niche: the head and sill across, the sides between them (2 mm
	# shallower, their ends tucked into the head and sill).
	var cw := 0.05
	for y: Array in [[ny0 - cw, ny0], [ny1, ny1 + cw]]:
		_slab_box(m, 1.383, 1.398, nz0 - cw, nz1 + cw, y[0], y[1], wood)
	for z: Array in [[nz0 - cw, nz0], [nz1, nz1 + cw]]:
		_slab_box(m, 1.385, 1.398, z[0], z[1], ny0 - 0.01, ny1 + 0.01, wood)
	arch_wall(m, -18.85, 1.55, y0, y1, SOUTH_Z, SOUTH_Z + 0.035, plaster)
	for s: float in [-1.0, 1.0]:
		var xa := -18.85 if s < 0.0 else ARCH_HW
		var xb := -ARCH_HW if s < 0.0 else 1.55
		_blocker(m, Vector3(xb - xa, 3.0, 0.08), Vector3((xa + xb) / 2.0, TOP + 1.5, SOUTH_Z + 0.02))
	# Skirting and crown along every wall: [face start, face end, inward normal]. The ones
	# along z stop 5 mm into the ones along x at inside corners, and are 2 mm shorter at both
	# edges (so no two tops or bottoms meet in a plane).
	var faces := [
		[Vector2(-18.7, -17.5), Vector2(-18.7, SOUTH_Z - 0.025), Vector2(1, 0)],
		[Vector2(-16.3, -17.5), Vector2(-16.3, 4.6), Vector2(-1, 0)],
		[Vector2(1.4, 4.625), Vector2(1.4, SOUTH_Z - 0.025), Vector2(-1, 0)],
		[Vector2(-16.335, 4.6), Vector2(1.41, 4.6), Vector2(0, 1)],
		[Vector2(-18.71, SOUTH_Z), Vector2(-ARCH_HW, SOUTH_Z), Vector2(0, -1)],
		[Vector2(ARCH_HW, SOUTH_Z), Vector2(1.41, SOUTH_Z), Vector2(0, -1)],
	]
	for f: Array in faces:
		var a: Vector2 = f[0]
		var b: Vector2 = f[1]
		var n: Vector2 = f[2]
		var along_x := absf(n.y) > 0.5
		for t: Array in [[TOP - 0.005, TOP + 0.14, 0.03], [CEIL - 0.13, CEIL + 0.005, 0.07]]:
			var h: float = t[1] - t[0] - (0.0 if along_x else 0.004)
			var d: float = t[2]
			var mid := (a + b) / 2.0 + n * d / 2.0
			var size := Vector3(b.x - a.x, h, d) if along_x else Vector3(d, h, b.y - a.y)
			Kit.add_box(m, size, Vector3(mid.x, (float(t[0]) + float(t[1])) / 2.0, mid.y), wood)
	# Wall lamps down the hall, each with its light.
	var lamps := [[Vector2(-18.68, -12.0), Vector2(1, 0)], [Vector2(-16.32, -4.5), Vector2(-1, 0)],
		[Vector2(-18.68, 2.0), Vector2(1, 0)], [Vector2(-11.0, 4.62), Vector2(0, 1)], [Vector2(-4.0, 4.62), Vector2(0, 1)],
		[Vector2(1.38, SKY_NICHE.x), Vector2(-1, 0)]]   # (the last over the sky panel)
	for l: Array in lamps:
		var p: Vector2 = l[0]
		var n: Vector2 = l[1]
		var yaw := atan2(n.x, n.y)
		Kit.add_box(m, Vector3(0.12, 0.24, 0.04), Vector3(p.x, TOP + 1.9, p.y) + Vector3(n.x, 0, n.y) * 0.022, brass, 0, Vector3(0, yaw, 0))
		var bulb := p + n * 0.12
		Kit.add_cylinder(m, 0.07, 0.16, Vector3(bulb.x, TOP + 1.98, bulb.y), Kit.mat(Color(1.0, 0.86, 0.62), 0.5, 0.0, 2.5), 0, 0.045, 14)
		var glow := p + n * 0.5
		var o := Kit.omni(m, Vector3(glow.x, TOP + 2.2, glow.y), Color(1.0, 0.84, 0.64), 0.9, 6.0)
		o.light_cull_mask = Kit.VIS_UPPER
	# Pictures: a gilt frame round a canvas of colour fields.
	var gilt := Kit.mat(Color(0.72, 0.56, 0.26), 0.35, 0.8)
	var pics := [[Vector2(-18.7, -8.0), Vector2(1, 0), Color("2d5d7b"), Color("e0b25c")],
		[Vector2(-16.3, -12.0), Vector2(-1, 0), Color("8c3b2f"), Color("e8dcc0")],
		[Vector2(-18.7, -1.0), Vector2(1, 0), Color("3d6b4f"), Color("d9c27a")],
		[Vector2(-7.5, 4.6), Vector2(0, 1), Color("5b3d6e"), Color("e6a15a")]]
	for pc: Array in pics:
		var p: Vector2 = pc[0]
		var n: Vector2 = pc[1]
		var yaw := atan2(n.x, n.y)
		var at := Vector3(p.x, TOP + 1.7, p.y)
		var nv := Vector3(n.x, 0, n.y)
		Kit.add_box(m, Vector3(1.1, 0.85, 0.04), at + nv * 0.022, gilt, 0, Vector3(0, yaw, 0))
		Kit.add_box(m, Vector3(0.96, 0.71, 0.05), at + nv * 0.03, Kit.tmat(pc[2], "plaster", 2.0, 0.9), 0, Vector3(0, yaw, 0))
		Kit.add_box(m, Vector3(0.5, 0.3, 0.044), at + nv * 0.035 + Vector3(0, 0.1, 0), Kit.tmat(pc[3], "plaster", 3.0, 0.9), 0, Vector3(0, yaw, 0))
	# Plants in the corners at both ends of the run east (the second was by the arch, in the way).
	m._plant(Vector3(-18.15, TOP, 6.45), 1.0)
	m._plant(Vector3(0.95, TOP, 5.02), 1.0)


# ---------------------------------------------------------------- the balcony

## The balcony's colliders, two Adirondack chairs side by side looking out at the cornhole,
## and (main adds it) the hookah between them.
static func build_balcony(m) -> void:
	var z0 := Facade.Z_IN
	var d := Facade.BALCONY_D
	# The railing's colliders, as high as the handrail: they stop you walking, but a jump clears
	# them (main's body starts 0.4 m over your feet) and you drop to the patio. Land on top of
	# the railing and you stand on it (Kit.LAYER_STAND).
	var rail := Kit.LAYER_STRUCTURE | Kit.LAYER_STAND
	_blocker(m, Vector3(Facade.BALCONY_HW * 2.0, RAIL_H, 0.16), Vector3(0, TOP + RAIL_H / 2.0, z0 + d - 0.12), 0.0, rail)
	for s: float in [-1.0, 1.0]:
		_blocker(m, Vector3(0.16, RAIL_H, d), Vector3(s * 2.13, TOP + RAIL_H / 2.0, z0 + d / 2.0), 0.0, rail)
		# The facade either side of the arch, up here.
		_blocker(m, Vector3(1.4, 3.0, 0.36), Vector3(s * (ARCH_HW + 0.7), TOP + 1.5, (Facade.Z_BACK + Facade.Z_FACE) / 2.0))
	_blocker(m, Vector3(Facade.BALCONY_HW * 2.0, 0.2, d), Vector3(0, TOP - 0.1, z0 + d / 2.0), 0.0, Kit.LAYER_FURNITURE)
	var paint := Kit.tmat(Color("2f6f73"), "grain", 1.5, 0.6)
	for s: float in [-1.0, 1.0]:
		adirondack(m, Vector3(s * CHAIRS_X, TOP, CHAIRS_Z), -s * CHAIRS_TURN, paint)


## An Adirondack chair standing at pos, facing +z turned by yaw: a slatted seat sloping back,
## a tall fanned back, wide flat arms on front legs, all from rounded boards.
static func adirondack(m: Node, pos: Vector3, yaw: float, wood: Material) -> void:
	var pv := Node3D.new()
	pv.position = pos
	pv.rotation.y = yaw
	m.add_child(pv)
	# Every board is a plank_mesh: edges rounded right over, ends rounded off like a ski's tip
	# (the legs' only a little, so they stand on their feet).
	# Seat slats across, sloping down to the back, 8 mm apart.
	for k in 6:
		var z := 0.3 - k * 0.1
		_board(pv, Vector3(0.6, 0.022, 0.092), Vector3(0, 0.4 - (0.3 - z) * 0.18, z), wood, 0.45, Vector3(-0.18, 0, 0))
	# Side rails under the seat (2 mm apart in x from the legs they cross).
	for s: float in [-1.0, 1.0]:
		_board(pv, Vector3(0.035, 0.09, 0.78), Vector3(s * 0.32, 0.34, -0.06), wood, 0.45, Vector3(-0.18, 0, 0))
		# Front legs up to the arms, back legs down from the seat's back.
		_board(pv, Vector3(0.04, 0.59, 0.08), Vector3(s * 0.362, 0.295, 0.24), wood, 0.2)
		_board(pv, Vector3(0.04, 0.42, 0.08), Vector3(s * 0.282, 0.2, -0.38), wood, 0.2, Vector3(0.15, 0, 0))
		# The arms: wide flat boards, a little wider at the front.
		_board(pv, Vector3(0.14, 0.024, 0.74), Vector3(s * 0.4, 0.612, -0.04), wood, 0.45)
		_board(pv, Vector3(0.04, 0.11, 0.05), Vector3(s * 0.392, 0.54, 0.31), wood, 0.3)
		# The back's two uprights at the arms' back ends.
		_board(pv, Vector3(0.04, 0.5, 0.05), Vector3(s * 0.33, 0.62, -0.4), wood, 0.3, Vector3(-0.35, 0, 0))
	# The back, in its own frame leaning back from the seat's back edge: seven slats fanning out a
	# little, their tops on a curve (the middle tallest), a few mm apart at the seat, opening to
	# about 2 cm at the top. Seen from above they follow a gentle arc (BACK_R) that hugs your
	# back, the outer ones further forward and turned in.
	var bk := Node3D.new()
	bk.position = Vector3(0, 0.36, -0.32)
	bk.rotation.x = -0.35
	pv.add_child(bk)
	for k in 7:
		var off := (k - 3) * 0.08
		var h := 0.92 - 0.14 * pow(absf(k - 3) / 3.0, 2.0)
		var x := off * (1.0 + 0.1 * h)
		_board(bk, Vector3(0.075, h, 0.02), Vector3(x, h / 2.0, x * x / (2.0 * BACK_R)), wood, 0.5,
			Vector3(0, -asin(x / BACK_R), -off * 0.25))
	# A cross rail behind the slats, a third of the way up, bowed to the same arc.
	_board(bk, Vector3(0.6, 0.06, 0.025), Vector3(0, 0.39, -0.027), wood, 0.45, Vector3.ZERO, BACK_R)


## One of a chair's boards (see plank_mesh), no collider.
static func _board(parent: Node3D, size: Vector3, pos: Vector3, wood: Material, tip: float, rot := Vector3.ZERO, bend := 0.0) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = plank_mesh(size, tip, bend)
	mi.material_override = wood
	mi.layers = Kit.vis_layers
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)


## A board of `size` whose thinnest side is its thickness: its edges rounded right over (half
## the thickness), its ends rounded off in its own plane like a ski's tip (corners `tip` times
## its width in radius; 0.5 makes a half circle). bend: bowed to this radius along its length,
## its ends toward + thickness (0: straight). Vertices and normals only (for merge_static).
static func plank_mesh(size: Vector3, tip := 0.45, bend := 0.0) -> ArrayMesh:
	var key := "%s|%.3f|%.3f" % [size, tip, bend]
	if _planks.has(key):
		return _planks[key]
	var t := 0
	var l := 0
	for i in 3:
		if size[i] < size[t]:
			t = i
		if size[i] > size[l]:
			l = i
	var w := 3 - t - l
	var hl: float = size[l] / 2.0
	var hw: float = size[w] / 2.0
	var re: float = size[t] / 2.0
	var rc := clampf(tip * size[w], re + 0.002, minf(hl, hw))
	var seg := 5                 # per rounded corner
	var rings := 6               # round the edge, bottom face to top
	# Points along each long edge between the corners, so a bowed board bends smoothly.
	var nl := maxi(int(ceil((hl - rc) * 2.0 / 0.06)) - 1, 0) if bend > 0.0 else 0
	var cx := hl - rc
	var cy := hw - rc
	var pts: Array[Vector3] = []
	var nrm: Array[Vector3] = []
	var ring_n := 0
	for j in rings + 1:
		var th := -PI / 2.0 + PI * j / rings
		var inset := re * (1.0 - cos(th))
		# Round the outline: corner (+,+), the +b edge, corner (-,+), corner (-,-), the -b edge,
		# corner (+,-). Mirror (b to -b) of point i is point (count - 1 - i).
		var outline: Array[Vector4] = []   # a, b, normal a, normal b
		for c in 4:
			var ca := cx if c == 0 or c == 3 else -cx
			var cb := cy if c < 2 else -cy
			for s in seg + 1:
				var ph := PI / 2.0 * (c + float(s) / seg)
				outline.append(Vector4(ca + (rc - inset) * cos(ph), cb + (rc - inset) * sin(ph), cos(ph), sin(ph)))
			if c == 0 or c == 2:
				var sg := 1.0 if c == 0 else -1.0
				for k in range(1, nl + 1):
					outline.append(Vector4(sg * lerpf(cx, -cx, float(k) / (nl + 1)), sg * (hw - inset), 0.0, sg))
		ring_n = outline.size()
		for o: Vector4 in outline:
			var p := Vector3.ZERO
			p[l] = o.x
			p[w] = o.y
			p[t] = re * sin(th) + (o.x * o.x / (2.0 * bend) if bend > 0.0 else 0.0)
			var n := Vector3.ZERO
			n[l] = cos(th) * o.z
			n[w] = cos(th) * o.w
			n[t] = sin(th)
			pts.append(p)
			nrm.append(n.normalized())
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j in rings:
		for i in ring_n:
			var a := j * ring_n + i
			var a2 := j * ring_n + (i + 1) % ring_n
			Kit._tri(st, pts, nrm, a, a2, a2 + ring_n)
			Kit._tri(st, pts, nrm, a, a2 + ring_n, a + ring_n)
	# The faces: strips across between each outline point and its mirror.
	for j: int in [0, rings]:
		var o := j * ring_n
		for i in ring_n / 2 - 1:
			Kit._tri(st, pts, nrm, o + i, o + i + 1, o + ring_n - 2 - i)
			Kit._tri(st, pts, nrm, o + i, o + ring_n - 2 - i, o + ring_n - 1 - i)
	var mesh := st.commit()
	_planks[key] = mesh
	return mesh
