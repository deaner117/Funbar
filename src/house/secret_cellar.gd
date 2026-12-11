extends RefCounted
## The secret room's two long walls (mansion._secret_room builds them, on Kit.VIS_SECRET):
## - the west wall is a library, wall to wall and floor to ceiling: eleven bays of shelves full of
##   books (now and then a gap, or a few lying in a pile), a cornice, and a library ladder
##   hooked on a brass rail;
## - the east wall is a wine and whisky cellar: three runs of diamond-bin racks (slats crossing
##   at 45 degrees, over panelled cupboards) with a few round bottles lying in a pile in most
##   bins, neck out and tilted up a little as they're kept (dark green, brown and black glass, coloured foils; a few clear ones of white and rosé), with big bottles
##   standing on the shelves above; and between the runs two glass display cases of rare
##   spirits, backlit (an emissive back panel, no extra lamp), on cupboards: decanters, square
##   and tall bottles and a few odd shapes, each with its label and its spirit to its own level.
##
## Cost: the shelves, racks and cases are plain boxes merged with the rest of the room (a few
## draw calls, per material); the books are one MultiMesh (about 1,900 boxes, 8 triangles each);
## every bottle is in one mesh with one material (about 64,000 triangles: about 160 lying, whole,
## with a base and a label, 12
## sides round, and the standing ones; but the secret bottle, a mesh of its own, SECRET_NEAR,
## one more draw call); the cases' glass is
## one see-through MultiMesh (thin panes, one layer of overdraw). All drawn only while the
## secret room can be seen (room_cull), and the books and bottles go with the Debug page's
## "Facade, cellar" switch.

const Kit := preload("res://src/core/kit.gd")

## The long walls' inner faces, and how far along them the cases run (clear of the end walls'
## trim and casings).
const WEST := -20.8
const EAST := -14.2
const NORTH := -16.71
const SOUTH := -7.29
## Off the wall (in front of the crown moulding and chair rail) and deep.
const OFF := 0.09
const DEPTH := 0.38
## The tops of the library's and cellar's cases, and their cornices above.
const TOP := 3.4
const CORNICE := 0.12

## The library: bays along the wall, and its shelves' tops (books stand on them).
const BAYS := 11
const SHELF_0 := 0.12
const SHELF_STEP := 0.365
const SHELVES := 9
const PANEL := 0.04   # the uprights between bays
## Where the ladder stands (z of its middle) and the rail it hangs on (height).
const LADDER_Z := -9.6
const RAIL_Y := 2.78

## The cellar, south to north: [kind, width].
const RUNS := [["rack", 2.2], ["case", 1.5], ["rack", 2.01], ["case", 1.5], ["rack", 2.21]]
## The racks' diamond bins (their side, and so their width and height corner to corner) and
## slats, from RACK_BASE (a panelled cupboard under them) up to RACK_TOP; display shelves above.
const BIN := 0.27
const DIAG := BIN * 1.41421356
const RACK_BASE := 0.93   # (the display cases' cupboards and stone tops reach the same height)
const SLAT := 0.012
const RACK_TOP := 2.3
const FRAME := 0.03   # each run's end panels

## The secret bottle (secret_room.gd: turning it changes the guest's outfit): the wine bottle
## lying nearest here, in the south rack (by the door) at about shoulder height. It's built on
## its own, to turn about its own axis, with a label part way round it (navy with a crimson band,
## as the secret book, "Chardon Marie 1969" on it in gold script) and a crimson foil.
const SECRET_NEAR := Vector3(EAST - OFF - DEPTH * 0.5, 1.45, -8.4)
const SECRET_NAVY := Color("1f3b5a")
const SECRET_CRIMSON := Color("8c2f39")
## Its label's lettering, gold, in a copperplate script (fonts/PinyonScript-Regular.ttf): each
## line [text, its width along the label (m, at most), its middle's height up the bottle].
const SECRET_TEXT := [["Chardon Marie", 0.072, 0.1], ["1969", 0.026, 0.07]]
const SECRET_GOLD := Color(1.0, 0.84, 0.4)
## How much bolder than the font the lettering is: its glyphs are drawn again SECRET_BOLD m off
## each way (round a ring of BOLD_STAMPS), so every stroke is about twice that thicker. (Godot's
## embolden can't be used: TextMesh drops the script's overlapping, emboldened loops.)
const SECRET_BOLD := 0.00035
const BOLD_STAMPS := 6
## Bottle parts (the mesh's UV.x): glass, a paper label, a foil or a cap.
const GLASS := 0.0
const LABEL := 0.5
const FOIL := 1.0

## One material for every bottle: the colour is in the vertices (glass, the spirit inside,
## labels and foils), UV.x says which; glass gets a gloss and a soft glow at its edges, more
## for the backlit ones (COLOR.a).
const BOTTLE_SHADER := """
shader_type spatial;
render_mode cull_back;

void fragment() {
	float part = UV.x;
	float glass = part < 0.25 ? 1.0 : 0.0;
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	ALBEDO = COLOR.rgb;
	ROUGHNESS = part < 0.25 ? 0.08 : (part < 0.75 ? 0.8 : 0.35);
	METALLIC = part > 0.75 ? 0.55 : 0.0;
	EMISSION = glass * (COLOR.rgb * (0.12 + 0.9 * COLOR.a) + vec3(0.06 + 0.25 * COLOR.a) * fres);
}
"""


## Builds both walls into m (the mansion: its _collider). Returns the books, the bottles and the
## secret bottle (for the Debug switch; the mansion keeps the secret one for secret_room.gd).
static func build(m: Node3D, wood: Material, brass: Material) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 69420
	var bottles := Bottles.new()
	var out := []
	out.append(_library(m, wood, brass, rng))
	_cellar(m, wood, brass, rng, bottles)
	var secret := bottles.secret(m, SECRET_NEAR)
	out.append(bottles.instance(m))
	out.append(secret)
	return out


# ---------------------------------------------------------------- the library

static func _library(m: Node3D, wood: Material, brass: Material, rng: RandomNumberGenerator) -> Node3D:
	var back := WEST + OFF
	var front := back + DEPTH
	var len := SOUTH - NORTH
	var zc := (NORTH + SOUTH) / 2.0
	var xc := (back + front) / 2.0
	var dark := Kit.mat(Color("1c130d"), 0.9)
	# Back, plinth (set back), shelves (set back 15 mm from the uprights' fronts), uprights,
	# top and cornice.
	Kit.add_box(m, Vector3(0.012, TOP - 0.002, len), Vector3(back + 0.006, TOP / 2.0 + 0.001, zc), dark)
	Kit.add_box(m, Vector3(DEPTH - 0.05, SHELF_0 - 0.027, len - 0.006), Vector3(back + 0.014 + (DEPTH - 0.05) / 2.0, (SHELF_0 - 0.025) / 2.0 + 0.002, zc), wood)
	for k in SHELVES + 1:
		var y := SHELF_0 + k * SHELF_STEP
		if k == SHELVES:
			y = TOP
		Kit.add_box(m, Vector3(DEPTH - 0.029, 0.025, len - 0.006), Vector3(back + 0.014 + (DEPTH - 0.029) / 2.0, y - 0.0125, zc), wood)
	var pitch := (len - PANEL) / BAYS
	for k in BAYS + 1:
		Kit.add_box(m, Vector3(DEPTH - 0.014, TOP - 0.002, PANEL), Vector3(back + 0.014 + (DEPTH - 0.014) / 2.0, TOP / 2.0 + 0.001, NORTH + PANEL / 2.0 + k * pitch), wood)
	Kit.add_box(m, Vector3(DEPTH + 0.02, 0.03, len), Vector3(back + 0.012 + (DEPTH + 0.008) / 2.0, TOP + 0.017, zc), wood)
	Kit.add_box(m, Vector3(0.05, CORNICE - 0.03, len - 0.004), Vector3(front + 0.003, TOP + 0.034 + (CORNICE - 0.03) / 2.0, zc), wood)
	# The ladder's rail on brackets, and the ladder: two stiles from the floor up to hooks over
	# the rail, and rungs.
	var rail_x := front + 0.11
	Kit.add_cylinder(m, 0.012, len - 0.3, Vector3(rail_x, RAIL_Y, zc), brass, 0, -1.0, 10, Vector3(PI / 2.0, 0, 0))
	for k in range(1, BAYS, 2):
		var z := NORTH + PANEL / 2.0 + k * pitch
		Kit.add_box(m, Vector3(0.106, 0.016, 0.016), Vector3(front + 0.055, RAIL_Y, z), brass)
	var foot := Vector3(front + 0.62, 0.0, LADDER_Z)
	var hook := Vector3(rail_x + 0.03, RAIL_Y + 0.02, LADDER_Z)
	var up := (hook - foot).normalized()
	var tilt := atan2(hook.x - foot.x, hook.y - foot.y)   # lean back toward the shelves
	var stile_len := foot.distance_to(hook)
	for s: float in [-0.22, 0.22]:
		var mid := (foot + hook) / 2.0 + Vector3(0, 0, s)
		Kit.add_box(m, Vector3(0.035, stile_len, 0.05), mid, wood, 0, Vector3(0, 0, -tilt))
		Kit.add_box(m, Vector3(0.05, 0.012, 0.012), hook + Vector3(-0.02, 0.004, s), brass)
	var rungs := int(stile_len / 0.3)
	for k in range(1, rungs + 1):
		var p := foot + up * (k * 0.3)
		Kit.add_cylinder(m, 0.013, 0.44, p + Vector3(0.0, 0.0, 0.0), wood, 0, -1.0, 8, Vector3(PI / 2.0, 0, 0))
	# A wheel at each foot.
	for s: float in [-0.22, 0.22]:
		Kit.add_cylinder(m, 0.03, 0.02, foot + Vector3(0, 0.03, s), brass, 0, -1.0, 10, Vector3(PI / 2.0, 0, 0))
	# Solid to walk into, and the ladder's foot too.
	m._collider(m, Vector3(DEPTH, TOP, len), Vector3(xc, TOP / 2.0, zc), Kit.LAYER_STRUCTURE)
	m._collider(m, Vector3(0.6, 2.0, 0.5), Vector3(front + 0.3, 1.0, LADDER_Z), Kit.LAYER_STRUCTURE)
	# The books.
	var xforms: Array[Transform3D] = []
	var colors: Array = []
	for k in BAYS:
		var z0 := NORTH + PANEL + k * pitch + 0.004
		var z1 := NORTH + (k + 1) * pitch - 0.004
		for r in SHELVES:
			_books(front - 0.016, SHELF_0 + r * SHELF_STEP + 0.002, z0, z1, rng, xforms, colors)
	return Kit.add_multimesh(m, _book_mesh(), xforms, Kit.mm_mat(0.75), colors)


## A row of books on a shelf top at y between z0 and z1, their spines (facing +x) near x.
static func _books(x: float, y: float, z0: float, z1: float, rng: RandomNumberGenerator, xforms: Array[Transform3D], colors: Array) -> void:
	var palette := [Color("6b1e1e"), Color("3c1414"), Color("1f3d2b"), Color("17301f"), Color("1d2a44"), Color("2b2b2b"),
		Color("7a5230"), Color("a0783c"), Color("5a2340"), Color("c9b48a"), Color("8c2f39"), Color("3a4a5c")]
	var face := Basis(Vector3.UP, PI / 2.0)   # the book's +z (its spine) to +x
	var room := SHELF_STEP - 0.025 - 0.006
	var z := z1
	while z > z0:
		var roll := rng.randf()
		if roll < 0.04:
			z -= rng.randf_range(0.08, 0.2)   # a gap
			continue
		var col: Color = (palette[rng.randi() % palette.size()] as Color).darkened(rng.randf_range(0.0, 0.35))
		var d := rng.randf_range(0.17, 0.24)
		var sx := x - rng.randf_range(0.0, 0.012)
		if roll < 0.07 and z - z0 > 0.32:
			# A pile lying flat: each its own size.
			var l := rng.randf_range(0.2, 0.27)
			var h := 0.0
			for i in rng.randi_range(2, 5):
				var t := rng.randf_range(0.025, 0.05)
				if h + t > room:
					break
				var b := face * Basis(Vector3.BACK, PI / 2.0) * Basis.from_scale(Vector3(t, l, d))
				xforms.append(Transform3D(b, Vector3(sx - d / 2.0, y + h + t / 2.0, z - 0.01 - l / 2.0 + rng.randf_range(-0.01, 0.01))))
				colors.append((palette[rng.randi() % palette.size()] as Color).darkened(rng.randf_range(0.0, 0.35)))
				h += t + 0.001
			z -= l + 0.03
			continue
		var w := rng.randf_range(0.022, 0.06)
		if z - w < z0:
			break
		var h := minf(rng.randf_range(0.21, 0.33), room)
		xforms.append(Transform3D(face * Basis.from_scale(Vector3(w, h, d)), Vector3(sx - d / 2.0, y + h / 2.0, z - w / 2.0)))
		colors.append(col)
		z -= w + 0.003


## A book as a unit box with only the faces that show on a shelf (spine +z, top, sides), the
## top a little paler (pages).
static func _book_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var faces := [[Vector3(0, 0, 0.5), Vector3(0.5, 0, 0), Vector3(0, 0.5, 0), Color(1, 1, 1)],
		[Vector3(0, 0.5, 0), Vector3(0.5, 0, 0), Vector3(0, 0, 0.5), Color(1, 1, 1)],
		[Vector3(0.5, 0, 0), Vector3(0, 0, 0.5), Vector3(0, 0.5, 0), Color(0.8, 0.8, 0.8)],
		[Vector3(-0.5, 0, 0), Vector3(0, 0, 0.5), Vector3(0, 0.5, 0), Color(0.8, 0.8, 0.8)]]
	for f: Array in faces:
		var c: Vector3 = f[0]
		var u: Vector3 = f[1]
		var v: Vector3 = f[2]
		var n := c.normalized()
		var p := [c - u - v, c + u - v, c + u + v, c - u + v]
		var order := [0, 1, 2, 0, 2, 3]
		if ((p[1] as Vector3) - p[0]).cross((p[2] as Vector3) - p[0]).dot(n) > 0.0:
			order = [0, 2, 1, 0, 3, 2]
		for k: int in order:
			st.set_color(f[3])
			st.set_normal(n)
			st.add_vertex(p[k])
	return st.commit()


# ---------------------------------------------------------------- the cellar

## A run's frame: local x along the wall (from its north end, southward), y up, z out into the
## room; to the world.
static func _run_frame(z_north: float) -> Transform3D:
	return Transform3D(Basis(Vector3(0, 0, 1), Vector3.UP, Vector3(-1, 0, 0)), Vector3(EAST - OFF, 0.0, z_north))


## A box given in a run's frame.
static func _box(m: Node3D, t: Transform3D, size: Vector3, centre: Vector3, mat: Material) -> void:
	Kit.add_box(m, Vector3(size.z, size.y, size.x), t * centre, mat)


static func _cellar(m: Node3D, wood: Material, brass: Material, rng: RandomNumberGenerator, bottles: Bottles) -> void:
	var dark := Kit.mat(Color("150e09"), 0.9)
	var stone := Kit.mat(Color("2b2a2c"), 0.25)
	var glow := Kit.mat(Color(1.0, 0.72, 0.42), 0.9, 0.0, 0.45)
	var panes: Array[Transform3D] = []
	var z := NORTH
	for i in range(RUNS.size() - 1, -1, -1):   # (listed south to north)
		var w: float = RUNS[i][1]
		var t := _run_frame(z)
		# The end panels, full height, and the top and cornice over the run.
		for x: float in [FRAME / 2.0, w - FRAME / 2.0]:
			_box(m, t, Vector3(FRAME - 0.002, TOP - 0.002, DEPTH), Vector3(x, TOP / 2.0 + 0.001, DEPTH / 2.0), wood)
		_box(m, t, Vector3(w - 0.004, 0.03, DEPTH + 0.02), Vector3(w / 2.0, TOP + 0.017, (DEPTH + 0.02) / 2.0), wood)
		_box(m, t, Vector3(w - 0.006, CORNICE - 0.03, 0.05), Vector3(w / 2.0, TOP + 0.034 + (CORNICE - 0.03) / 2.0, DEPTH + 0.003), wood)
		_box(m, t, Vector3(w - 2.0 * FRAME, TOP - 0.002, 0.012), Vector3(w / 2.0, TOP / 2.0 + 0.001, 0.006), dark)
		if RUNS[i][0] == "rack":
			_rack(m, t, w, wood, dark, rng, bottles)
		else:
			_case(m, t, w, wood, stone, glow, brass, rng, bottles, panes)
		z += w
	var glass := Kit.mat(Color(0.82, 0.9, 0.95, 0.1), 0.05)
	Kit.add_multimesh(m, Kit.box_mesh(Vector3.ONE), panes, glass)
	m._collider(m, Vector3(DEPTH, TOP, SOUTH - NORTH), Vector3(EAST - OFF - DEPTH / 2.0, TOP / 2.0, (NORTH + SOUTH) / 2.0), Kit.LAYER_STRUCTURE)


## A run of diamond bins from RACK_BASE up to RACK_TOP (slats crossing at 45 degrees, as a wine
## rack's), over a panelled cupboard as high as the display cases' cupboards, with a few bottles
## lying in a pile in the bottom of most bins; and two shelves of big bottles standing above.
static func _rack(m: Node3D, t: Transform3D, w: float, wood: Material, dark: Material, rng: RandomNumberGenerator, bottles: Bottles) -> void:
	var inner := w - 2.0 * FRAME
	var h := RACK_TOP - RACK_BASE
	# The cupboard and its raised panels (about half a metre wide each).
	var cup := RACK_BASE - 0.03
	_box(m, t, Vector3(inner - 0.004, cup - 0.004, DEPTH - 0.014), Vector3(w / 2.0, cup / 2.0, 0.014 + (DEPTH - 0.014) / 2.0), wood)
	var panels := maxi(2, roundi(inner / 0.55))
	var pw := inner / panels
	for k in panels:
		_box(m, t, Vector3(pw - 0.07, cup - 0.22, 0.012), Vector3(FRAME + (k + 0.5) * pw, cup / 2.0 + 0.02, DEPTH + 0.004), wood)
		# A dark groove round it (so it reads in the dim room).
		_box(m, t, Vector3(pw - 0.05, cup - 0.2, 0.004), Vector3(FRAME + (k + 0.5) * pw, cup / 2.0 + 0.02, DEPTH + 0.001), dark)
	# The cupboard's top (standing out over its panels) and the rack's top.
	_box(m, t, Vector3(inner - 0.002, 0.028, DEPTH + 0.01), Vector3(w / 2.0, RACK_BASE - 0.014, 0.012 + (DEPTH + 0.01) / 2.0), wood)
	_box(m, t, Vector3(inner - 0.002, 0.03, DEPTH - 0.017), Vector3(w / 2.0, RACK_TOP - 0.015, 0.014 + (DEPTH - 0.017) / 2.0), wood)
	# The slats: lines x - y = c (rising to the right) and x + y = c (rising to the left) in the
	# rack's own x (from its left end) and y (from its foot), c every DIAG; they meet on its foot
	# with a corner in the middle of the run. The ones rising left stand 3 mm back, so their
	# fronts don't meet the others' where they cross.
	var top := h - 0.03
	var x0 := fposmod(inner / 2.0, DIAG)
	for rising: float in [1.0, -1.0]:
		var c := x0 - (ceilf((top + x0) / DIAG) + 1.0) * DIAG
		while c < inner + top + DIAG:
			# Where the line (y = (x - c) rising, c - x falling) is inside the rack: x from a to b.
			var a := maxf(0.0, c) if rising > 0.0 else maxf(0.0, c - top)
			var b := minf(inner, c + top) if rising > 0.0 else minf(inner, c)
			var p0 := Vector2(a, (a - c) * rising)
			var p1 := Vector2(b, (b - c) * rising)
			c += DIAG
			if b - a < 0.01:
				continue
			var mid := (p0 + p1) / 2.0
			var len := p0.distance_to(p1) + SLAT
			var d := DEPTH - (0.014 if rising > 0.0 else 0.017)
			Kit.add_box(m, Vector3(d, SLAT, len), t * Vector3(FRAME + mid.x, RACK_BASE + mid.y, 0.014 + d / 2.0), wood, 0,
				Vector3(-(PI / 4.0 if rising > 0.0 else 3.0 * PI / 4.0), 0, 0))
	# The bottles: a pile in the V at the bottom of a bin (one, or two side by side over it, or
	# three...), necks out, tilted up a little; now and then a bin's empty. The bins cut off by
	# the rack's foot (their floor flat) get one or none.
	var wines := [[Color(0.06, 0.14, 0.08), 0.0], [Color(0.1, 0.06, 0.03), 0.0], [Color(0.03, 0.03, 0.03), 0.0],
		[Color(0.08, 0.12, 0.06), 0.0], [Color(0.85, 0.78, 0.5), 1.0], [Color(0.9, 0.55, 0.5), 1.0]]
	var foils := [Color("5a0f1a"), Color("141414"), Color("b8922e"), Color("9a9a9a"), Color("8c1c1c"), Color("1d2d55"), Color("e8e0d0")]
	var papers := [Color(0.9, 0.86, 0.76), Color(0.95, 0.94, 0.9), Color(0.08, 0.08, 0.08), Color(0.82, 0.72, 0.5), Color(0.55, 0.12, 0.14)]
	var r := Bottles.WINE_R + 0.003
	var slots := [Vector2(0, 0), Vector2(1, 0), Vector2(0, 1), Vector2(1, 1), Vector2(2, 0), Vector2(0, 2)]
	var v := 0
	while v * DIAG / 2.0 < top:
		var vy := v * DIAG / 2.0
		var vx := x0 + (DIAG / 2.0 if v % 2 == 1 else 0.0) - DIAG
		while vx < inner + DIAG:
			var piles: Array[Vector2] = []
			# The V whose corner is here, and on the foot the flat-floored bin beside it.
			var n: int = [0, 0, 1, 1, 1, 1, 2, 2, 3][rng.randi() % 9]
			if vx < 0.0 or vx > inner:
				n = 0   # (a bin cut off by the run's end: its V is outside, nothing to rest in)
			for i in n:
				var u: float = (2.0 * slots[i].x + 1.0) * r
				var q: float = (2.0 * slots[i].y + 1.0) * r
				piles.append(Vector2(vx + (u - q) / sqrt(2.0), vy + SLAT / sqrt(2.0) + (u + q) / sqrt(2.0)))
			if v == 0 and rng.randf() < 0.4:
				piles.append(Vector2(vx + DIAG / 2.0, 0.003 + r))
			var tilt := deg_to_rad(rng.randf_range(3.0, 5.0))
			for p: Vector2 in piles:
				if p.x - r < 0.004 or p.x + r > inner - 0.004 or p.y + r + 0.02 > top:
					continue
				var wine: Array = wines[rng.randi() % wines.size()] if rng.randf() < 0.9 else wines[4 + rng.randi() % 2]
				var foil: Color = foils[rng.randi() % foils.size()]
				var paper: Color = papers[absi(hash(p)) % papers.size()]   # (not from rng: the racks stay as they were)
				var b := Basis(Vector3.RIGHT, PI / 2.0 - tilt) * Basis(Vector3.UP, rng.randf() * TAU)
				var at := Vector3(FRAME + p.x, RACK_BASE + p.y, DEPTH + 0.015 - Bottles.WINE_LEN * cos(tilt))
				bottles.wine(t * Transform3D(b, at), wine[0], foil, paper, wine[1] > 0.5)
			vx += DIAG
		v += 1
	# Two shelves of big bottles standing above.
	for j in 2:
		var y := RACK_TOP + j * 0.55
		if j == 1:
			_box(m, t, Vector3(inner - 0.002, 0.025, DEPTH - 0.017), Vector3(w / 2.0, y - 0.0125, 0.014 + (DEPTH - 0.017) / 2.0), wood)
		var x := FRAME + rng.randf_range(0.06, 0.12)
		while x < w - FRAME - 0.1:
			var kind := rng.randi() % 4
			var br := bottles.radius(kind)
			if x + br > w - FRAME - 0.02:
				break
			bottles.spirit(kind, t * Transform3D(Basis(Vector3.UP, rng.randf() * TAU), Vector3(x + br, y + 0.001, DEPTH * 0.5)), rng, 0.15)
			x += 2.0 * br + rng.randf_range(0.04, 0.12)


## A glass display case on a cupboard: four glass shelves of rare spirits, backlit.
static func _case(m: Node3D, t: Transform3D, w: float, wood: Material, stone: Material, glow: Material, brass: Material,
		rng: RandomNumberGenerator, bottles: Bottles, panes: Array[Transform3D]) -> void:
	var inner := w - 2.0 * FRAME
	var base := 0.9
	var lid := 2.62
	# The cupboard, its doors' raised panels and pulls, and a stone top.
	_box(m, t, Vector3(inner - 0.004, base - 0.004, DEPTH - 0.014), Vector3(w / 2.0, base / 2.0, 0.014 + (DEPTH - 0.014) / 2.0), wood)
	for s: float in [-1.0, 1.0]:
		var cx := w / 2.0 + s * inner / 4.0
		_box(m, t, Vector3(inner / 2.0 - 0.07, base - 0.22, 0.012), Vector3(cx, base / 2.0 + 0.02, DEPTH + 0.004), wood)
		_box(m, t, Vector3(0.012, 0.09, 0.02), Vector3(w / 2.0 + s * 0.04, base * 0.62, DEPTH + 0.022), brass)
	_box(m, t, Vector3(w - 0.006, 0.03, DEPTH + 0.03), Vector3(w / 2.0, base + 0.015, (DEPTH + 0.03) / 2.0 + 0.002), stone)
	# The glowing back, the lid above the glass and a panel up to the top.
	var y0 := base + 0.03
	_box(m, t, Vector3(inner - 0.004, lid - y0 - 0.004, 0.01), Vector3(w / 2.0, (y0 + lid) / 2.0, 0.019), glow)
	_box(m, t, Vector3(inner - 0.004, 0.05, DEPTH - 0.014), Vector3(w / 2.0, lid + 0.025, 0.014 + (DEPTH - 0.014) / 2.0), wood)
	_box(m, t, Vector3(inner - 0.1, TOP - lid - 0.2, 0.012), Vector3(w / 2.0, (lid + 0.05 + TOP) / 2.0, 0.02), wood)
	# Front posts, glass shelves edged in brass, and the panes (front and sides).
	for x: float in [FRAME + 0.015, w - FRAME - 0.015]:
		_box(m, t, Vector3(0.03, lid - y0, 0.03), Vector3(x, (y0 + lid) / 2.0, DEPTH - 0.016), wood)
	var levels := [y0]
	for k in range(1, 4):
		var y := y0 + k * (lid - y0) / 4.0
		levels.append(y)
		_box(m, t, Vector3(inner - 0.064, 0.008, DEPTH - 0.06), Vector3(w / 2.0, y - 0.004, 0.025 + (DEPTH - 0.06) / 2.0), Kit.mat(Color(0.32, 0.38, 0.38), 0.05, 0.2))
		_box(m, t, Vector3(inner - 0.064, 0.012, 0.006), Vector3(w / 2.0, y - 0.004, DEPTH - 0.031), brass)
	var gh := lid - y0
	panes.append(t * Transform3D(Basis.from_scale(Vector3(inner - 0.064, gh - 0.004, 0.006)), Vector3(w / 2.0, (y0 + lid) / 2.0, DEPTH - 0.004)))
	for x: float in [FRAME + 0.004, w - FRAME - 0.004]:
		panes.append(t * Transform3D(Basis.from_scale(Vector3(0.006, gh - 0.004, DEPTH - 0.06)), Vector3(x, (y0 + lid) / 2.0, 0.03 + (DEPTH - 0.06) / 2.0)))
	# The bottles, spaced along each shelf.
	for y: float in levels:
		var x := FRAME + rng.randf_range(0.06, 0.1)
		while x < w - FRAME - 0.08:
			var kind := rng.randi() % 4
			var r := bottles.radius(kind)
			if x + 2.0 * r > w - FRAME - 0.05:
				break
			bottles.spirit(kind, t * Transform3D(Basis(Vector3.UP, rng.randf_range(-0.4, 0.4)), Vector3(x + r, y + 0.001, DEPTH * 0.5 + rng.randf_range(-0.03, 0.03))), rng, 1.0)
			x += 2.0 * r + rng.randf_range(0.05, 0.11)


# ---------------------------------------------------------------- bottles

## Every bottle, built into one mesh (vertex colours, UV.x the part; see BOTTLE_SHADER).
class Bottles:
	const WINE_R := 0.037
	const WINE_LEN := 0.3
	## Sides round a round bottle (12 looks round from a metre off; 6 was a hexagon).
	const ROUND := 12
	## The display bottles: [profile [[radius, height, part]...] (bottom up), sides, turned (rad),
	## where the label runs (heights), the shoulder's height (the spirit's highest level)].
	const SPIRITS := [
		# a tall round bottle
		[[[0.036, 0.0], [0.036, 0.215], [0.031, 0.235], [0.015, 0.268], [0.014, 0.285], [0.016, 0.288], [0.016, 0.31], [0.0, 0.312]], ROUND, 0.0, [0.05, 0.15], 0.22],
		# a square one
		[[[0.042, 0.0], [0.042, 0.19], [0.03, 0.215], [0.014, 0.235], [0.014, 0.255], [0.017, 0.258], [0.017, 0.285], [0.0, 0.287]], 4, PI / 4.0, [0.04, 0.14], 0.2],
		# a decanter with a ball stopper
		[[[0.055, 0.0], [0.07, 0.03], [0.074, 0.08], [0.062, 0.13], [0.03, 0.165], [0.018, 0.18], [0.024, 0.19], [0.016, 0.195], [0.03, 0.215], [0.028, 0.235], [0.0, 0.245]], ROUND, 0.0, [], 0.13],
		# a curvy gourd
		[[[0.042, 0.0], [0.05, 0.05], [0.04, 0.1], [0.034, 0.125], [0.046, 0.17], [0.032, 0.215], [0.013, 0.25], [0.013, 0.275], [0.015, 0.278], [0.015, 0.3], [0.0, 0.302]], ROUND, 0.0, [0.13, 0.2], 0.2],
	]
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var c := PackedColorArray()
	var uv := PackedVector2Array()
	var idx := PackedInt32Array()
	var _wines := []   # [xf, glass, foil, paper, clear] each, built by instance (all but the secret one)

	func radius(kind: int) -> float:
		var r := 0.0
		for p: Array in SPIRITS[kind][0]:
			r = maxf(r, p[0])
		return r * (1.42 if kind == 1 else 1.0)   # (the square one's corners)

	## A wine bottle lying (placed by xf: its axis +y, its base on the origin), the whole of it:
	## its base (rounded at the edge), its body with a paper label (colour paper), its shoulder,
	## neck and foil (colour foil); glass colour glass, clear ones show their wine.
	func wine(xf: Transform3D, glass: Color, foil: Color, paper: Color, clear: bool) -> void:
		_wines.append([xf, glass, foil, paper, clear])

	## A wine bottle into the mesh (wine()); no label all the way round if not label.
	func _wine(xf: Transform3D, glass: Color, foil: Color, paper: Color, clear: bool, label := true) -> void:
		var g := glass
		var rings := [[0.0, 0.0, g, GLASS], [WINE_R - 0.004, 0.0, g, GLASS], [WINE_R, 0.005, g, GLASS],
			[WINE_R, 0.05, g, GLASS], [WINE_R, 0.05, paper, LABEL], [WINE_R, 0.15, paper, LABEL], [WINE_R, 0.15, g, GLASS],
			[WINE_R, 0.2, g, GLASS], [0.02, 0.24, g, GLASS],
			[0.0145, 0.258, g, GLASS], [0.0145, 0.258, foil, FOIL], [0.0145, 0.296, foil, FOIL], [0.0, 0.3, foil, FOIL]]
		if not label:
			rings.remove_at(5)
			rings.remove_at(4)
		_lathe(xf, rings, ROUND, 0.0, 0.15 if clear else 0.0)

	## Takes the wine bottle lying nearest near out of the rest and makes it a mesh of its own in
	## parent ("SecretBottle", placed where it lay: its axis its +y, its base its origin), with a
	## label only part way round it, so it shows when it turns.
	func secret(parent: Node3D, near: Vector3) -> MeshInstance3D:
		var best := -1
		for i in _wines.size():
			var mid: Vector3 = (_wines[i][0] as Transform3D) * Vector3(0, WINE_LEN * 0.5, 0)
			if best < 0 or mid.distance_to(near) < ((_wines[best][0] as Transform3D) * Vector3(0, WINE_LEN * 0.5, 0)).distance_to(near):
				best = i
		if best < 0:
			return null
		var w: Array = _wines[best]
		_wines.remove_at(best)
		var b := Bottles.new()
		b._wine(Transform3D.IDENTITY, w[1], SECRET_CRIMSON, w[3], w[4], false)
		# The label, 140 degrees of it, 1.2 mm off the glass: navy, a crimson band at its top.
		b._patch(WINE_R + 0.0012, 0.055, 0.13, -1.22, 1.22, SECRET_NAVY)
		b._patch(WINE_R + 0.0012, 0.13, 0.145, -1.22, 1.22, SECRET_CRIMSON)
		var font := Kit.font("PinyonScript-Regular.ttf")
		for line: Array in SECRET_TEXT:
			b._lettering(line[0], font, line[1], line[2], WINE_R + 0.002, SECRET_GOLD, SECRET_BOLD)
		var mi := b._mesh(parent, "SecretBottle")
		mi.transform = w[0]
		return mi

	## A line of text round the bottle at radius r, as the glyphs' outlines (Godot's TextMesh,
	## its front faces only), bent round it: centred on the label (angle 0), width wide at most
	## (m, along the curve), its middle y up the bottle, reading round it with its letters' tops
	## toward the neck. Gold, shiny as a foil. bold (m): drawn again that far off round a ring
	## (BOLD_STAMPS), for strokes about 2 * bold thicker.
	func _lettering(text: String, font: Font, width: float, y: float, r: float, col: Color,
			bold := 0.0) -> void:
		var tm := TextMesh.new()
		tm.font = font
		tm.font_size = 64
		tm.pixel_size = 0.001
		tm.depth = 0.0
		tm.curve_step = 4.0
		tm.text = text
		var arr := tm.get_mesh_arrays()
		var pv: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var pn: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var pi: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		var box := AABB(pv[0], Vector3.ZERO)
		for p in pv:
			box = box.expand(p)
		var k := maxf(width - 2.0 * bold, 0.0) / maxf(box.size.x, 1e-6)
		var mid := box.get_center()
		# Bold: the glyphs again round a ring bold out (the copies' faces are the same colour on
		# the same curve, so where they overlap nothing shows).
		var stamps: Array[Vector2] = [Vector2.ZERO]
		if bold > 0.0:
			for s in BOLD_STAMPS:
				stamps.append(Vector2.from_angle(TAU * s / BOLD_STAMPS) * bold)
		for off: Vector2 in stamps:
			var base := v.size()
			for i in pv.size():
				var p := (pv[i] - mid) * k + Vector3(off.x, off.y, 0.0)
				var a := p.x / r
				var dir := Vector3(sin(a), 0.0, cos(a))
				v.append(dir * r + Vector3.UP * (y + p.y))
				n.append(dir)
				c.append(Color(col, 0.0))
				uv.append(Vector2(FOIL, y + p.y))
			for t in range(0, pi.size(), 3):
				if pn[pi[t]].z < 0.5:
					continue   # (a back face)
				_tri(base + pi[t], base + pi[t + 1], base + pi[t + 2])

	## A piece of label round the bottle at radius r, from height y0 to y1 and angle a0 to a1.
	func _patch(r: float, y0: float, y1: float, a0: float, a1: float, col: Color) -> void:
		var steps := 16
		var base := v.size()
		for s in steps + 1:
			var ang := lerpf(a0, a1, float(s) / steps)
			var dir := Vector3(sin(ang), 0.0, cos(ang))
			for y: float in [y0, y1]:
				v.append(dir * r + Vector3.UP * y)
				n.append(dir)
				c.append(Color(col, 0.0))
				uv.append(Vector2(LABEL, y))
		for s in steps:
			var p := base + s * 2
			_tri(p, p + 2, p + 3)
			_tri(p, p + 3, p + 1)

	## A display bottle of kind (SPIRITS), placed by xf (standing on its origin): a spirit of a
	## random colour to a random level, a label, a cap; glow is how backlit it is (0 to 1).
	func spirit(kind: int, xf: Transform3D, rng: RandomNumberGenerator, glow: float) -> void:
		var s: Array = SPIRITS[kind]
		var spirits := [Color(0.75, 0.42, 0.12), Color(0.6, 0.3, 0.08), Color(0.85, 0.6, 0.25), Color(0.45, 0.2, 0.06),
			Color(0.9, 0.85, 0.7), Color(0.2, 0.45, 0.25), Color(0.25, 0.35, 0.7)]
		var liquor: Color = spirits[rng.randi() % (spirits.size() if rng.randf() < 0.3 else 4)]
		var glass := Color(0.75, 0.8, 0.8) if rng.randf() < 0.8 else Color(0.35, 0.5, 0.4)
		var paper := [Color(0.92, 0.88, 0.78), Color(0.1, 0.1, 0.1), Color(0.6, 0.12, 0.12), Color(0.85, 0.75, 0.45)][rng.randi() % 4] as Color
		var cap := [Color("2b1a10"), Color("b8922e"), Color("141414"), Color("6b1e1e")][rng.randi() % 4] as Color
		var level: float = float(s[4]) * rng.randf_range(0.45, 1.0)
		var label: Array = s[3]
		var prof: Array = s[0]
		var cap_from: float = prof[-4][1] if kind != 2 else 0.19   # the last few rings are the cap (or stopper)
		# Rings bottom up, split where the spirit, the label and the cap start and stop.
		var cuts: Array[float] = [level]
		if not label.is_empty():
			cuts.append_array([label[0], label[1]])
		var rings := []
		var prev_y := -1.0
		for i in prof.size():
			var y: float = prof[i][1]
			var r: float = prof[i][0]
			if i > 0:
				var y0: float = prof[i - 1][1]
				var r0: float = prof[i - 1][0]
				var between: Array[float] = []
				for cy in cuts:
					if cy > y0 + 0.001 and cy < y - 0.001:
						between.append(cy)
				between.sort()
				for cy in between:
					var rr := lerpf(r0, r, (cy - y0) / (y - y0))
					rings.append([rr, cy - 0.0005, _col(cy - 0.001, level, label, cap_from, liquor, glass, paper, cap), _part(cy - 0.001, label, cap_from)])
					rings.append([rr, cy + 0.0005, _col(cy + 0.001, level, label, cap_from, liquor, glass, paper, cap), _part(cy + 0.001, label, cap_from)])
			if y >= cap_from and prev_y < cap_from and i > 0:
				# A hard edge where the cap starts.
				rings.append([r, y, _col(y - 0.001, level, label, cap_from, liquor, glass, paper, cap), _part(y - 0.001, label, cap_from)])
			rings.append([r, y, _col(y + 0.0001, level, label, cap_from, liquor, glass, paper, cap), _part(y + 0.0001, label, cap_from)])
			prev_y = y
		_lathe(xf, rings, s[1], s[2], glow)

	static func _part(y: float, label: Array, cap_from: float) -> float:
		if y >= cap_from:
			return FOIL
		if not label.is_empty() and y > label[0] and y < label[1]:
			return LABEL
		return GLASS

	static func _col(y: float, level: float, label: Array, cap_from: float, liquor: Color, glass: Color, paper: Color, cap: Color) -> Color:
		if y >= cap_from:
			return cap
		if not label.is_empty() and y > label[0] and y < label[1]:
			return paper
		return liquor * glass if y < level else glass * 0.35

	## Adds a lathed shape: rings [[radius, height, colour, part]...] up its +y axis, sides round
	## (turned by turn), placed by xf; glow into the colours' alpha.
	func _lathe(xf: Transform3D, rings: Array, sides: int, turn: float, glow: float) -> void:
		var base := v.size()
		var per := sides + 1
		for k in rings.size():
			var r: float = rings[k][0]
			var y: float = rings[k][1]
			# The outline's slope here (from its neighbours at other heights), for the normal.
			var a := k - 1
			while a > 0 and is_equal_approx(float(rings[a][1]), y) and is_equal_approx(float(rings[a][0]), r):
				a -= 1
			var b := k + 1
			while b < rings.size() - 1 and is_equal_approx(float(rings[b][1]), y) and is_equal_approx(float(rings[b][0]), r):
				b += 1
			a = maxi(a, 0)
			b = mini(b, rings.size() - 1)
			var dr: float = float(rings[b][0]) - float(rings[a][0])
			var dy: float = float(rings[b][1]) - float(rings[a][1])
			var n2 := Vector2(dy, -dr).normalized() if Vector2(dr, dy).length() > 1e-6 else Vector2(0, 1)
			var col: Color = rings[k][2]
			col.a = glow
			for s in per:
				var ang := turn + TAU * s / sides
				var dir := Vector3(sin(ang), 0.0, cos(ang))
				n.append((xf.basis * (dir * n2.x + Vector3.UP * n2.y)).normalized())
				v.append(xf * (dir * r + Vector3.UP * y))
				c.append(col)
				uv.append(Vector2(rings[k][3], y))
		for k in rings.size() - 1:
			if is_equal_approx(float(rings[k][1]), float(rings[k + 1][1])) and is_equal_approx(float(rings[k][0]), float(rings[k + 1][0])):
				continue
			for s in sides:
				var p := base + k * per + s
				_tri(p, p + 1, p + per + 1)
				_tri(p, p + per + 1, p + per)

	func _tri(a: int, b: int, d: int) -> void:
		if (v[b] - v[a]).cross(v[d] - v[a]).dot(n[a] + n[b] + n[d]) > 0.0:
			idx.append_array([a, d, b])
		else:
			idx.append_array([a, b, d])

	## The mesh, in parent (the wine bottles lying built into it now).
	func instance(parent: Node3D) -> MeshInstance3D:
		for w: Array in _wines:
			_wine(w[0], w[1], w[2], w[3], w[4])
		_wines.clear()
		var mi := _mesh(parent, "CellarBottles")
		if OS.is_debug_build():
			print("Secret cellar: %d bottle triangles" % (idx.size() / 3))
		return mi

	func _mesh(parent: Node3D, name: String) -> MeshInstance3D:
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = v
		arr[Mesh.ARRAY_NORMAL] = n
		arr[Mesh.ARRAY_COLOR] = c
		arr[Mesh.ARRAY_TEX_UV] = uv
		arr[Mesh.ARRAY_INDEX] = idx
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var sh := Shader.new()
		sh.code = BOTTLE_SHADER
		var mat := ShaderMaterial.new()
		mat.shader = sh
		var mi := MeshInstance3D.new()
		mi.name = name
		mi.mesh = mesh
		mi.material_override = mat
		mi.layers = Kit.vis_layers
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(mi)
		return mi
