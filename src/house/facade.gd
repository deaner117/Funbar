extends RefCounted
## The back of the house as seen from the patio and the lawn: a Greek temple front in pale
## stone, 12 m tall to the cornice, with a pediment over the middle. Built in code like the rest
## of the mansion (mansion.gd calls build() from _patio and counts it all as structure).
##
## There's only one storey behind it, but it reads as three: an arcade of arches on the ground
## floor, arched niches with little balustrades above, and square attic panels under the
## cornice, with a belt course between each. Six fluted Ionic columns run up through all three
## to the entablature in the middle; pilasters do the same along the wings. Nothing is glass: the
## arches and niches are blind, 30 cm deep, with a darker stone at the back. The middle arch is
## the doorway (the same size as before), with a carved fan over the door and a balcony above.
##
## Cost: it's built from a few materials, and Kit.merge_static() makes each of them one mesh
## (per area), so it adds only a handful of draw calls; the balusters are one MultiMesh. No
## lights, no transparency.
##
## Layout: the old back wall (z = 7.06, 8 cm thick, with the doorway) is now the dark stone at
## the back of every arch. A 32 cm "skin" of dressed stone stands in front of it, pierced by
## the arches (Z_BACK to Z_FACE). Everything else is in front of the skin, set 2 cm into it so
## no two faces share a plane.

const Kit := preload("res://src/core/kit.gd")

const Z_BACK := 7.08     # the skin's back: 2 cm into the old wall (7.02 to 7.10)
const Z_FACE := 7.40     # the skin's face
const Z_IN := 7.38       # where things in front of the skin start
const HALF := 21.5       # the facade's half-width
const TOP := 12.05       # top of the cornice
const SEG := 10          # segments in a quarter of an arch

## Columns (middle block) and pilasters (wings): x of each axis, mirrored.
const COLUMNS := [3.1, 6.65, 10.2]
const PILASTERS := [13.8, 17.4, 21.0]
## Bay centres between them (0 is the doorway's bay).
const BAYS := [0.0, 4.875, 8.425, 12.0, 15.6, 19.2]
const MID := 10.95       # the middle block's entablature and pediment half-width
const COL_Z := 7.8       # the columns' axis
const COL_R := 0.48      # shaft radius at the bottom (0.41 at the top)

## The storeys: ground floor to the first belt course, the second floor to the next, then the
## attic up to the entablature.
const BELT1 := 5.55
const BELT2 := 8.75
const ARCHITRAVE := 10.4

## Doorway arch: half-width and top (it springs at DOOR_TOP - DOOR_HW).
const DOOR_HW := 1.6
const DOOR_TOP := 5.2

## The balcony over the door: its floor is the upstairs floor (upstairs.gd), and the arch
## behind it (the middle niche, opened through) leads into the upstairs hallway.
const BALCONY_Y := 6.2
const BALCONY_D := 2.7
const BALCONY_HW := 2.2

static var stone: StandardMaterial3D    # the skin: dressed blocks
static var marble: StandardMaterial3D   # columns, mouldings, cornices
static var recess: StandardMaterial3D   # the back of the arches and niches
static var accent: StandardMaterial3D   # frieze, tympanum, the fan over the door


static func materials() -> void:
	stone = Kit.tmat(Color("e2d6bf"), "ashlar", 0.5, 0.85)
	marble = Kit.tmat(Color("f2ede3"), "plaster", 0.6, 0.6)
	recess = Kit.tmat(Color("8a7d6a"), "plaster", 0.5, 0.95)
	accent = Kit.tmat(Color("566c80"), "plaster", 0.5, 0.8)


## Builds the facade under root (the mansion). The old wall behind it is the mansion's own.
static func build(root: Node3D) -> void:
	materials()
	_skin(root)
	_ground_floor(root)
	_upper_floors(root)
	for s: float in [-1.0, 1.0]:
		for x: float in COLUMNS:
			_column(root, s * x)
		for x: float in PILASTERS:
			_pilaster(root, s * x)
	_entablature(root)
	_pediment(root)
	_parapet(root)
	_balusters(root)
	# The house's ends, seen from past the corners.
	for s: float in [-1.0, 1.0]:
		_box(root, Vector3(0.24, TOP - 0.02, 14.78), Vector3(s * (HALF - 0.1), TOP / 2.0 - 0.01, -0.01), stone)
	# Colliders: the skin either side of the doorway, and each column's pedestal and shaft.
	for s: float in [-1.0, 1.0]:
		_blocker(root, Vector3(HALF - DOOR_HW, 4.0, Z_FACE - Z_BACK), Vector3(s * (HALF + DOOR_HW) / 2.0, 2.0, (Z_BACK + Z_FACE) / 2.0))
		for x: float in COLUMNS:
			_blocker(root, Vector3(1.3, 4.0, 1.3), Vector3(s * x, 2.0, COL_Z))
		for x: float in PILASTERS:
			_blocker(root, Vector3(1.1, 4.0, 0.47), Vector3(s * x, 2.0, Z_IN + 0.235))


# ---------------------------------------------------------------- the skin

## Each storey's openings: [x, half-width, sill, top, arched].
static func _openings(band: int) -> Array:
	var out: Array = []
	for s: float in [-1.0, 1.0]:
		for i in BAYS.size():
			var x: float = BAYS[i] * s
			if i == 0 and s > 0.0:
				continue
			match band:
				0:
					out.append([x, DOOR_HW, 0.0, DOOR_TOP, true] if i == 0 else [x, 1.0, 0.9, 4.9, true])
				1:
					# The middle one is the arch onto the balcony: its sill 3 mm under the floors either side.
					out.append([x, 1.0, BALCONY_Y - 0.003, 8.55, true] if i == 0 else [x, 0.7, 6.4, 8.45, true])
				2:
					out.append([x, 2.2 if i == 0 else 0.95, 9.2, 10.1, false])
	out.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	return out


static func _skin(root: Node3D) -> void:
	_pierced(root, 0.0, BELT1, _openings(0))
	_pierced(root, BELT1, BELT2, _openings(1))
	_pierced(root, BELT2, ARCHITRAVE, _openings(2))
	_pierced(root, ARCHITRAVE, TOP, [])


## The skin between heights y0 and y1, across the whole width, with openings (see _openings).
## Cut into simple outlines at each opening's centre line: [prev centre, next centre].
static func _pierced(root: Node3D, y0: float, y1: float, holes: Array) -> void:
	var cuts: Array = [-HALF]
	for h: Array in holes:
		cuts.append(h[0])
	cuts.append(HALF)
	for i in cuts.size() - 1:
		var l: float = cuts[i]
		var r: float = cuts[i + 1]
		var a: Array = holes[i - 1] if i > 0 else []
		var b: Array = holes[i] if i < holes.size() else []
		var p := PackedVector2Array()
		# Up the right-hand side, round the left half of the opening there.
		if b.is_empty():
			p.append_array([Vector2(r, y0), Vector2(r, y1)])
		else:
			var bx: float = b[0]
			var w: float = b[1]
			var sill: float = b[2]
			var spring: float = b[3] - (w if b[4] else 0.0)
			if sill > y0:
				p.append_array([Vector2(r, y0), Vector2(r, sill), Vector2(bx - w, sill)])
			else:
				p.append(Vector2(bx - w, y0))
			p.append(Vector2(bx - w, spring))
			if b[4]:
				for k in range(1, SEG + 1):
					var t := PI - PI / 2.0 * k / SEG
					p.append(Vector2(bx + w * cos(t), spring + w * sin(t)))
			else:
				p.append(Vector2(bx, spring))
			p.append(Vector2(r, y1))
		# Down the left-hand side, round the right half of the opening there.
		p.append(Vector2(l, y1))
		if not a.is_empty():
			var ax: float = a[0]
			var w: float = a[1]
			var sill: float = a[2]
			var spring: float = a[3] - (w if a[4] else 0.0)
			p.append(Vector2(ax, a[3]))
			if a[4]:
				for k in range(1, SEG + 1):
					var t := PI / 2.0 - PI / 2.0 * k / SEG
					p.append(Vector2(ax + w * cos(t), spring + w * sin(t)))
			else:
				p.append(Vector2(ax + w, spring))
			p.append(Vector2(ax + w, sill))
			if sill > y0:
				p.append_array([Vector2(l, sill), Vector2(l, y0)])
		else:
			p.append(Vector2(l, y0))
		_slab(root, p, Z_BACK, Z_FACE, stone)


# ---------------------------------------------------------------- storeys

static func _ground_floor(root: Node3D) -> void:
	# Base course, broken by the doorway.
	for s: float in [-1.0, 1.0]:
		var x0 := DOOR_HW
		var x1 := HALF + 0.06
		_box(root, Vector3(x1 - x0, 0.9, 0.17), Vector3(s * (x0 + x1) / 2.0, 0.45, Z_IN + 0.085), marble)
	for o: Array in _openings(0):
		_arch_trim(root, o, 0.18)
	# Belt course: a band with a small cornice on it.
	_band(root, BELT1, 0.2, 0.14, marble)
	_band(root, BELT1 + 0.2, 0.15, 0.22, marble)
	# The fan over the door: a half-disc of stone with ribs, under the arch.
	var hub := Vector2(0.0, 3.32)
	var fan := PackedVector2Array()
	for k in 2 * SEG + 1:
		var t := PI * k / (2 * SEG)
		fan.append(hub + Vector2(cos(t), sin(t)) * 1.42)
	_slab(root, fan, 7.09, 7.14, marble)
	var hub_pts := PackedVector2Array()
	for k in SEG + 1:
		var t := PI * k / SEG
		hub_pts.append(hub + Vector2(cos(t), sin(t)) * 0.32)
	_slab(root, hub_pts, 7.13, 7.17, accent)
	for k in range(1, 12):
		var t := PI * k / 12.0
		var mid := hub + Vector2(cos(t), sin(t)) * 0.87
		_box(root, Vector3(1.1, 0.045, 0.03), Vector3(mid.x, mid.y, 7.15), accent, Vector3(0, 0, t))
	# A bar across under it, on the door's lintel (1 cm clear of the lintel and the wall).
	_box(root, Vector3(DOOR_HW * 2.0 + 0.04, 0.15, 0.08), Vector3(0, 3.255, 7.15), marble)


static func _upper_floors(root: Node3D) -> void:
	for o: Array in _openings(1):
		_arch_trim(root, o, 0.13)
	_band(root, BELT2, 0.25, 0.16, marble)
	for o: Array in _openings(2):
		# The attic panels: a plain frame round each.
		var x: float = o[0]
		var w: float = o[1]
		for s: float in [-1.0, 1.0]:
			_box(root, Vector3(0.12, 1.14, 0.07), Vector3(x + s * (w + 0.06), 9.65, Z_IN + 0.035), marble)
		for y: float in [9.14, 10.16]:
			_box(root, Vector3(w * 2.0 + 0.24, 0.12, 0.07), Vector3(x, y, Z_IN + 0.035), marble)
	# The balcony over the door, on two big carved brackets either side of the door's arch.
	_box(root, Vector3(BALCONY_HW * 2.0, 0.2, BALCONY_D), Vector3(0, BALCONY_Y - 0.1, Z_IN + BALCONY_D / 2.0), marble)
	for s: float in [-1.0, 1.0]:
		_bracket(root, s * 1.95)
		# The handrails, the sides 2 mm lower where they meet the front's.
		_box(root, Vector3(0.12, 0.08, BALCONY_D - 0.06), Vector3(s * 2.13, BALCONY_Y + 0.798, Z_IN + (BALCONY_D - 0.06) / 2.0), marble)
	_box(root, Vector3(4.38, 0.08, 0.12), Vector3(0, BALCONY_Y + 0.8, Z_IN + BALCONY_D - 0.12), marble)


## One of the balcony's brackets (x: its middle), seen from the side a deep curve from the
## slab's front edge down into the wall, with a scroll at its foot.
static func _bracket(root: Node3D, x: float) -> void:
	var p := PackedVector2Array()
	var top := BALCONY_Y - 0.2
	var foot := 4.55
	for k in 9:
		# The underside: a quarter ellipse from under the slab's front down to the wall.
		var t := PI / 2.0 * k / 8.0
		p.append(Vector2(-(top - (top - foot) * sin(t)), Z_IN + 0.3 + (BALCONY_D - 0.65 - 0.3) * cos(t)))
	p.append(Vector2(-foot, Z_IN))
	p.append(Vector2(-top, Z_IN))
	p.reverse()
	var mi := MeshInstance3D.new()
	mi.mesh = Kit.prism_mesh(p, x - 0.12, x + 0.12)
	mi.rotation.z = -PI / 2.0   # the outline is (-y, z), extruded along x
	mi.material_override = marble
	mi.layers = Kit.vis_layers
	root.add_child(mi)
	Kit.add_cylinder(root, 0.13, 0.26, Vector3(x, foot + 0.1, Z_IN + 0.22), marble, 0, -1.0, 18, Vector3(0, 0, PI / 2))
	Kit.add_cylinder(root, 0.05, 0.28, Vector3(x, foot + 0.1, Z_IN + 0.22), accent, 0, -1.0, 10, Vector3(0, 0, PI / 2))


## An arch's (or niche's) trim: a moulded ring round the head, a keystone, and imposts where it
## springs. width: the ring's width.
static func _arch_trim(root: Node3D, o: Array, width: float) -> void:
	var x: float = o[0]
	var w: float = o[1]
	var top: float = o[3]
	var spring := top - w
	var ring := PackedVector2Array()
	for k in 2 * SEG + 1:
		var t := PI * k / (2 * SEG)
		ring.append(Vector2(x + cos(t) * (w + width), spring + sin(t) * (w + width)))
	for k in range(2 * SEG, -1, -1):
		var t := PI * k / (2 * SEG)
		ring.append(Vector2(x + cos(t) * w, spring + sin(t) * w))
	_slab(root, ring, Z_FACE, Z_FACE + 0.07, marble)
	_box(root, Vector3(width * 1.8, width * 2.4, 0.15), Vector3(x, top + width * 0.6, Z_IN + 0.075), marble)
	for s: float in [-1.0, 1.0]:
		_box(root, Vector3(width + 0.06, 0.1, 0.1), Vector3(x + s * (w + width / 2.0 + 0.03), spring - 0.05, Z_IN + 0.05), marble)


## A moulding along the whole width, `depth` out from the skin.
static func _band(root: Node3D, y: float, height: float, depth: float, m: Material) -> void:
	_box(root, Vector3(HALF * 2.0 + 0.12, height, depth + 0.02), Vector3(0, y + height / 2.0, Z_IN + (depth + 0.02) / 2.0), m)


# ---------------------------------------------------------------- columns

static func _column(root: Node3D, x: float) -> void:
	var c := Vector3(x, 0, COL_Z)
	# Pedestal: base, die, cap.
	_box(root, Vector3(1.4, 0.18, 1.35), c + Vector3(0, 0.09, -0.01), marble)
	_box(root, Vector3(1.24, 0.66, 1.26), c + Vector3(0, 0.49, -0.01), marble)
	_box(root, Vector3(1.4, 0.1, 1.35), c + Vector3(0, 0.87, -0.01), marble)
	# Base mouldings: two rolls with a hollow between.
	Kit.add_lathe(root, PackedVector2Array([Vector2(0, 0.92), Vector2(0.62, 0.92), Vector2(0.64, 0.97),
		Vector2(0.62, 1.02), Vector2(0.53, 1.04), Vector2(0.51, 1.08), Vector2(0.56, 1.11),
		Vector2(0.55, 1.15), Vector2(COL_R, 1.17), Vector2(0, 1.17)]), c, marble, 32)
	var shaft := MeshInstance3D.new()
	shaft.mesh = _shaft_mesh(COL_R, 0.41, 9.8 - 1.17)
	shaft.material_override = marble
	shaft.layers = Kit.vis_layers
	shaft.position = c + Vector3(0, 1.17, 0)
	root.add_child(shaft)
	Kit.add_lathe(root, PackedVector2Array([Vector2(0, 9.78), Vector2(0.44, 9.78), Vector2(0.45, 9.83),
		Vector2(0.42, 9.86), Vector2(0.5, 9.94), Vector2(0.48, 10.0), Vector2(0, 10.0)]), c, marble, 32)
	_capital(root, c, 9.8, 1.1, 0.55, 1.1)


## An Ionic capital on top of a shaft ending at height y: two scrolls (volutes) either side
## joined by a cushion, and the abacus on top (w wide, abacus_d deep). depth: half the scrolls'
## length along z. c: the shaft's axis at the floor.
static func _capital(root: Node3D, c: Vector3, y: float, w: float, depth: float, abacus_d: float) -> void:
	_box(root, Vector3(w * 0.92, 0.17, depth * 1.8), c + Vector3(0, y + 0.3, 0), marble)
	for s: float in [-1.0, 1.0]:
		var v := c + Vector3(s * w * 0.4, y + 0.24, 0)
		Kit.add_cylinder(root, 0.17, depth * 1.85, v, marble, 0, -1.0, 20, Vector3(PI / 2, 0, 0))
		# The scroll's eye and its outer turn, on the front.
		Kit.add_cylinder(root, 0.055, depth * 1.85 + 0.06, v, accent, 0, -1.0, 12, Vector3(PI / 2, 0, 0))
		Kit.add_lathe(root, _ring_profile(0.11, 0.022), v + Vector3(0, 0, depth * 0.925), marble, 16, Vector3(PI / 2, 0, 0))
	_box(root, Vector3(w, 0.09, abacus_d), c + Vector3(0, y + 0.565, 0), marble)


## A ring (torus) of radius r and tube radius t round +y, as a lathe profile.
static func _ring_profile(r: float, t: float) -> PackedVector2Array:
	var p := PackedVector2Array()
	for k in 13:
		var a := TAU * k / 12.0
		p.append(Vector2(r + cos(a) * t, sin(a) * t))
	return p


## A fluted shaft of height h, radius r0 at the bottom swelling slightly as it narrows to r1
## (entasis), with 24 flutes. Up from the origin along +y.
static func _shaft_mesh(r0: float, r1: float, h: float) -> ArrayMesh:
	const FLUTES := 24
	const PER := 6
	const RINGS := 10
	var n := FLUTES * PER
	# The outline across, at radius 1: each flute a hollow between narrow flat fillets.
	var sec := PackedVector2Array()
	for i in n:
		var ph := float(i % PER) / PER
		var k := 1.0 - 0.07 * sin(PI * clampf((ph - 0.1) / 0.8, 0.0, 1.0))
		var a := TAU * i / n
		sec.append(Vector2(cos(a), sin(a)) * k)
	var norms := PackedVector2Array()
	for i in n:
		var d := sec[(i + 1) % n] - sec[(i - 1 + n) % n]
		norms.append(Vector2(d.y, -d.x).normalized())
	if norms[0].dot(sec[0]) < 0.0:
		for i in n:
			norms[i] = -norms[i]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j in RINGS:
		var t0 := float(j) / RINGS
		var t1 := float(j + 1) / RINGS
		var ra := r0 - (r0 - r1) * t0 * t0
		var rb := r0 - (r0 - r1) * t1 * t1
		var sa := (r0 - r1) * 2.0 * t0 / h
		var sb := (r0 - r1) * 2.0 * t1 / h
		for i in n:
			var i2 := (i + 1) % n
			var pts: Array[Vector3] = [
				Vector3(sec[i].x * ra, t0 * h, sec[i].y * ra), Vector3(sec[i].x * rb, t1 * h, sec[i].y * rb),
				Vector3(sec[i2].x * rb, t1 * h, sec[i2].y * rb), Vector3(sec[i2].x * ra, t0 * h, sec[i2].y * ra)]
			var nrm: Array[Vector3] = [
				Vector3(norms[i].x, sa, norms[i].y).normalized(), Vector3(norms[i].x, sb, norms[i].y).normalized(),
				Vector3(norms[i2].x, sb, norms[i2].y).normalized(), Vector3(norms[i2].x, sa, norms[i2].y).normalized()]
			Kit._tri(st, pts, nrm, 0, 1, 2)
			Kit._tri(st, pts, nrm, 0, 2, 3)
	return st.commit()


## A flat pilaster with a pedestal, base and Ionic capital, along the wings.
static func _pilaster(root: Node3D, x: float) -> void:
	var front := Z_IN + 0.32
	_box(root, Vector3(1.24, 0.18, 0.5), Vector3(x, 0.09, Z_IN + 0.25), marble)
	_box(root, Vector3(1.1, 0.66, 0.45), Vector3(x, 0.49, Z_IN + 0.225), marble)
	_box(root, Vector3(1.24, 0.1, 0.5), Vector3(x, 0.87, Z_IN + 0.25), marble)
	_box(root, Vector3(1.0, 0.2, 0.38), Vector3(x, 1.02, Z_IN + 0.19), marble)
	_box(root, Vector3(0.86, 9.84 - 1.12, front - Z_IN), Vector3(x, (1.12 + 9.84) / 2.0, (Z_IN + front) / 2.0), marble)
	# Fluting: shallow darker grooves down the face.
	for k in 5:
		var gx := x + (k - 2) * 0.15
		_box(root, Vector3(0.06, 8.1, 0.01), Vector3(gx, 5.55, front + 0.004), recess)
	# A flat echinus under the scrolls.
	_box(root, Vector3(0.96, 0.14, 0.4), Vector3(x, 9.9, Z_IN + 0.2), marble)
	_capital(root, Vector3(x, 0, Z_IN + 0.2), 9.8, 1.0, 0.24, 0.46)


# ---------------------------------------------------------------- entablature and roofline

static func _entablature(root: Node3D) -> void:
	# [x0, x1, how far forward]: the middle block stands forward over its columns.
	for part: Array in [[-HALF - 0.12, -MID + 0.02, 0.37], [-MID, MID, 0.88], [MID - 0.02, HALF + 0.12, 0.37]]:
		var x0: float = part[0]
		var x1: float = part[1]
		var f: float = part[2]
		var cx := (x0 + x1) / 2.0
		var w := x1 - x0
		# Architrave in two steps, the frieze, a row of dentils, the cornice and its top moulding.
		_slab_box(root, cx, w, ARCHITRAVE, 10.65, f, marble)
		_slab_box(root, cx, w, 10.65, 10.95, f + 0.04, marble)
		_slab_box(root, cx, w, 10.95, 11.55, f + 0.01, accent)
		var dentils := int(w / 0.2)
		for k in dentils:
			var dx := x0 + (k + 0.5) * w / dentils
			_box(root, Vector3(0.1, 0.12, 0.16), Vector3(dx, 11.61, Z_IN + f + 0.07), marble)
		_slab_box(root, cx, w, 11.67, 11.95, f + 0.4, marble)
		_slab_box(root, cx, w, 11.95, TOP, f + 0.32, marble)
	# The name over the columns.
	# Gilt Roman capitals (Cinzel), widely spaced as on a temple's frieze.
	var name := Kit.label("SAM AND DEAN WORLDWIDE", 0.5, Color(0.95, 0.82, 0.5))
	name.font = Kit.font("Cinzel.ttf", 700, 10)
	name.position = Vector3(0, 11.25, Z_IN + 0.91 + 0.006)   # 6 mm off the frieze's face
	root.add_child(name)


## A box across x (centred cx, width w) from y0 to y1, from inside the skin out to f in front of it.
static func _slab_box(root: Node3D, cx: float, w: float, y0: float, y1: float, f: float, m: Material) -> void:
	_box(root, Vector3(w, y1 - y0, f + 0.02), Vector3(cx, (y0 + y1) / 2.0, Z_IN + (f + 0.02) / 2.0), m)


static func _pediment(root: Node3D) -> void:
	var slope := deg_to_rad(15.0)
	var apex := TOP + MID * tan(slope)
	# The tympanum, set back under the raking cornices.
	var tw := MID - 0.1
	_slab(root, PackedVector2Array([Vector2(-tw, TOP - 0.02), Vector2(tw, TOP - 0.02), Vector2(0, TOP + tw * tan(slope))]),
		Z_IN, Z_IN + 0.75, accent)
	# Raking cornices.
	for s: float in [-1.0, 1.0]:
		var length := MID / cos(slope) + 0.35
		var mid := Vector2(s * MID / 2.0, TOP + MID / 2.0 * tan(slope))
		var up := Vector2(s * sin(slope), cos(slope))
		var c := mid + up * 0.24
		_box(root, Vector3(length, 0.48, 1.36), Vector3(c.x, c.y, Z_FACE + 0.68), marble, Vector3(0, 0, -s * slope))
	# A medallion with the initials in the middle.
	var med := Vector3(0, TOP + 1.25, Z_IN + 0.75)
	Kit.add_cylinder(root, 0.85, 0.12, med + Vector3(0, 0, 0.05), marble, 0, -1.0, 40, Vector3(PI / 2, 0, 0))
	Kit.add_lathe(root, _ring_profile(0.85, 0.06), med + Vector3(0, 0, 0.11), marble, 40, Vector3(PI / 2, 0, 0))
	var initials := Kit.label("S·D", 0.62, Color(0.33, 0.42, 0.52))
	initials.font = Kit.font("Cinzel.ttf", 700, 4)
	initials.position = med + Vector3(0, 0, 0.116)
	root.add_child(initials)
	# Urns at the top and the two corners.
	_urn(root, Vector3(0, apex + 0.55, Z_IN + 0.69), 1.5, true)
	for s: float in [-1.0, 1.0]:
		_urn(root, Vector3(s * (MID - 0.1), TOP + 0.95, Z_IN + 0.69), 1.3, true)


## The roof balustrade's piers: the pediment's corner, then over each pilaster.
const PIERS := [MID - 0.1, 13.8, 17.4, 21.0]
const PIER_W := 0.55


## The balustrade along the top of the wings: a plinth, the rail, and a pier with an urn over
## each pilaster. (The balusters themselves are in _balusters.)
static func _parapet(root: Node3D) -> void:
	for s: float in [-1.0, 1.0]:
		var x0: float = PIERS[0] + PIER_W / 2.0 - 0.02
		var x1: float = PIERS[-1] + PIER_W / 2.0 - 0.02
		var cx := s * (x0 + x1) / 2.0
		_box(root, Vector3(x1 - x0, 0.16, 0.42), Vector3(cx, TOP + 0.08, Z_IN + 0.21), marble)
		_box(root, Vector3(x1 - x0, 0.13, 0.46), Vector3(cx, TOP + 0.87, Z_IN + 0.23), marble)
		for x: float in PILASTERS:
			_urn(root, Vector3(s * x, TOP + 0.95, Z_IN + 0.25), 1.1, true)


## An urn on its pier; pier: whether to stand it on a block (scale k).
static func _urn(root: Node3D, at: Vector3, k: float, pier: bool) -> void:
	if pier:
		_box(root, Vector3(PIER_W, 1.0, PIER_W), at - Vector3(0, 0.5, 0), marble)
		_box(root, Vector3(PIER_W + 0.1, 0.08, PIER_W + 0.1), at - Vector3(0, 0.04, 0), marble)
	var p := PackedVector2Array()
	for q: Vector2 in [Vector2(0, 0), Vector2(0.16, 0), Vector2(0.16, 0.05), Vector2(0.08, 0.09), Vector2(0.08, 0.15),
			Vector2(0.21, 0.3), Vector2(0.24, 0.42), Vector2(0.18, 0.56), Vector2(0.12, 0.6), Vector2(0.16, 0.65),
			Vector2(0.06, 0.68), Vector2(0.03, 0.78), Vector2(0, 0.79)]:
		p.append(q * k)
	Kit.add_lathe(root, p, at, marble, 16)


## Every baluster on the facade, in one MultiMesh: the roof balustrade, the balcony over the door
## and the little rails across the second-floor niches.
static func _balusters(root: Node3D) -> void:
	var xf: Array[Transform3D] = []
	var put := func(x: float, y: float, z: float, h: float) -> void:
		xf.append(Transform3D(Basis.IDENTITY.scaled(Vector3(h / 0.75, h, h / 0.75)), Vector3(x, y, z)))
	# Roof, between the piers.
	for s: float in [-1.0, 1.0]:
		for i in PIERS.size() - 1:
			var a: float = PIERS[i] + PIER_W / 2.0 + 0.15
			var b: float = PIERS[i + 1] - PIER_W / 2.0 - 0.15
			var count := int((b - a) / 0.24)
			for k in count + 1:
				put.call(s * lerpf(a, b, float(k) / count), TOP + 0.16, Z_IN + 0.21, 0.65)
	# Balcony.
	for k in 17:
		put.call(-2.0 + k * 0.25, BALCONY_Y, Z_IN + BALCONY_D - 0.12, 0.76)
	for s: float in [-1.0, 1.0]:
		var z := Z_IN + 0.2
		while z < Z_IN + BALCONY_D - 0.3:
			put.call(s * 2.13, BALCONY_Y, z, 0.76)
			z += 0.25
	# Niches on the second floor.
	for o: Array in _openings(1):
		if float(o[0]) == 0.0:
			continue
		for k in 6:
			put.call(float(o[0]) - 0.5 + k * 0.2, 6.4, 7.3, 0.5)
		_box(root, Vector3(1.44, 0.07, 0.11), Vector3(o[0], 6.935, 7.3), marble)
	var profile := PackedVector2Array([Vector2(0, 0), Vector2(0.075, 0), Vector2(0.075, 0.06), Vector2(0.05, 0.1),
		Vector2(0.045, 0.18), Vector2(0.08, 0.42), Vector2(0.085, 0.52), Vector2(0.05, 0.66), Vector2(0.04, 0.71),
		Vector2(0.065, 0.73), Vector2(0.07, 0.75), Vector2(0, 0.75)])
	var unit := PackedVector2Array()
	for q in profile:
		unit.append(Vector2(q.x, q.y / 0.75))
	Kit.add_multimesh(root, Kit.lathe_mesh(unit, 10), xf, marble)


# ---------------------------------------------------------------- helpers

static func _box(root: Node3D, size: Vector3, pos: Vector3, m: Material, rot := Vector3.ZERO) -> void:
	Kit.add_box(root, size, pos, m, 0, rot)


## A slab in the wall's plane: outline poly (x, y), from z0 out to z1.
static func _slab(root: Node3D, poly: PackedVector2Array, z0: float, z1: float, m: Material) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = Kit.prism_mesh(poly, -z1, -z0)
	mi.rotation.x = -PI / 2.0
	mi.material_override = m
	mi.layers = Kit.vis_layers
	root.add_child(mi)


## An invisible box the player (and balls) bump into.
static func _blocker(root: Node3D, size: Vector3, pos: Vector3) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = Kit.LAYER_STRUCTURE
	body.collision_mask = 0
	body.position = pos
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	body.add_child(cs)
	root.add_child(body)
