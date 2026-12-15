extends Node3D
## Sam and Dean Worldwide: the mansion, built from shapes in code. Floor is y = 0 everywhere;
## x is east, -z is north.
##
##                 Game Room            (air hockey, Connect Four, arcade, bar)
##                     |
##   Lounge ------ Grand Hall ------ Gym   (fireplace + jukebox | basketball)
##                     |
##                   Patio               (outdoors at sunset: pool, fire pit, BBQ, string
##                     |                  lights, speakers)
##                   Lawn                (cornhole, hot tub: hot_tub.gd)
##
## Surfaces get detail textures (Kit.tmat), furniture is built from rounded boxes, and
## repeated small things (balusters, bulbs, books, leaves, flowers) are MultiMeshes so they
## cost one draw call each.
##
## `structure` (walls, floors, ceilings, trim, the grounds, the pool) is hidden in "My room"
## mode, leaving the furniture and games standing in your real room through passthrough.

const Kit := preload("res://src/core/kit.gd")
const Fire := preload("res://src/hangout/fire.gd")
const Illusions := preload("res://src/house/illusions.gd")
const HotTub := preload("res://src/hangout/hot_tub.gd")
const Facade := preload("res://src/house/facade.gd")
const Upstairs := preload("res://src/house/upstairs.gd")
const DiveTower := preload("res://src/hangout/dive_tower.gd")
const SecretCellar := preload("res://src/house/secret_cellar.gd")
const SecretDesk := preload("res://src/house/secret_desk.gd")

const NAME := "SAM AND DEAN WORLDWIDE"
const WALL_T := 0.2
const DOOR_W := 2.4
const DOOR_H := 3.0
const POOL := Rect2(2, 11, 6, 8)   # x, z, width, length
const WATER_Y := -0.12
const POOL_FLOOR := -1.3
## The deep end under the diving tower (dive_tower.gd): the floor slopes from POOL_FLOOR at
## z DEEP_Z.x down to DEEP_FLOOR at z DEEP_Z.y and stays there to the pool's south end.
const DEEP_FLOOR := -3.8
const DEEP_Z := Vector2(13.6, 15.0)
## The ladder on the pool's west side (its rails 0.5 m apart round z LADDER_Z). You walk in and
## out between its rails: a ramp (pool_floor) from the coping, LADDER_TOP west of the pool's
## edge, down to the pool's floor LADDER_FOOT east of it.
const LADDER_Z := 13.0
const LADDER_HALF := 0.35   # the ramp's half width (full height); it blends to the sides over 0.1 m
const LADDER_TOP := 0.5
const LADDER_FOOT := 0.9
const POOL_EDGE := 0.15     # the blocker round the pool (pool_blocker) reaches this far past its edge
const PATIO_GAP := 2.2   # half-width of the opening from the patio down to the lawn
## The opening behind the lounge's middle bookshelf into the secret room: (centre x, width,
## height). The bookshelf (secret_room.gd) covers it, with 5 cm to spare each side.
const SECRET_DOOR := Vector3(-16.8, 1.9, 2.95)
## How far the secret room's marble goes before it repeats (m).
const SECRET_MARBLE := 3.5
## The lounge's three bookshelves stand at x -19, -16.8 (the secret door) and -14.6, z -6.55.
const SHELF_X := [-19.0, -16.8, -14.6]
const SHELF_Z := -6.55
## Free spots on them, where the secret book can start (one at random): [shelf, row, x]. The
## books leave a SLOT_GAP wide gap at each.
const BOOK_SLOTS := [[0, 1, -0.42], [0, 2, 0.38], [1, 2, 0.245], [1, 1, -0.5], [2, 1, 0.3], [2, 2, -0.35]]
const SLOT_GAP := 0.058

const WATER_SHADER := """
shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_opaque;
uniform vec4 deep : source_color = vec4(0.04, 0.36, 0.56, 1.0);
uniform vec4 shallow : source_color = vec4(0.22, 0.72, 0.82, 1.0);
void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	VERTEX.y += 0.01 * sin(w.x * 2.3 + TIME * 1.4) + 0.007 * sin(w.z * 3.1 - TIME * 1.1);
}
void fragment() {
	vec3 w = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float a = sin(w.x * 6.0 + TIME * 1.7) + sin(w.z * 7.3 - TIME * 1.3) + sin((w.x + w.z) * 4.1 + TIME * 2.1);
	float b = cos(w.x * 5.2 - TIME * 1.5) + cos(w.z * 6.1 + TIME * 1.9);
	vec3 n = normalize(vec3(a * 0.045, 1.0, b * 0.045));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	float sparkle = pow(abs(sin(a * 1.3) * sin(b * 1.7)), 8.0);
	ALBEDO = mix(shallow.rgb, deep.rgb, 0.5 + 0.15 * a) + vec3(sparkle * 0.3);
	ROUGHNESS = 0.04;
	SPECULAR = 0.9;
	ALPHA = mix(0.7, 0.96, fres);
}
"""

## Room name -> [standing spot, yaw] (yaw 0 faces north / -z).
var spawns := {
	"Grand Hall": [Vector3(0, 0, 4.0), 0.0],
	"Game Room": [Vector3(0, 0, -8.6), 0.0],
	"Gym": [Vector3(8.6, 0, 0), -PI / 2],
	"Lounge": [Vector3(-8.6, 0, 0), PI / 2],
	"Patio": [Vector3(0, 0, 8.6), PI],
}
## Where main puts the games and props: name -> [position, yaw] (yaw turns the thing's +z
## front), except "pool" -> [Rect2 (x, z), water height].
var anchors := {
	"air_hockey": [Vector3(-6.5, 0, -13.0), 0.0],
	"connect_four": [Vector3(-2.8, 0, -11.4), 0.0],
	"maze": [Vector3(-4.6, 0, -26.25), 0.0],
	"pinball": [Vector3(-1.6, 0, -25.9), 0.0],
	"racer": [Vector3(2.4, 0, -25.9), 0.0],
	"gallery": [Vector3(9.4, 0, -18.4), 0.0],
	"skee_1": [Vector3(9.2, 0, -15.0), -PI / 2],
	"skee_2": [Vector3(9.2, 0, -13.9), -PI / 2],
	"hoops": [Vector3(9.2, 0, -10.2), -PI / 2],
	"bartender": [Vector3(-12.95, 0, -17.0), PI / 2],
	"secret_shelf": [Vector3(SHELF_X[1], 0, SHELF_Z), 0.0],   # the lounge's middle bookshelf (its door)
	"hoop": [Vector3(20.75, 0, 0), -PI / 2],
	"ball_rack": [Vector3(15.5, 0, 5.2), PI],
	"scoreboard": [Vector3(14.0, 3.45, -6.8), 0.0],
	"scorer_table": [Vector3(11.6, 0, -3.9), 0.0],
	"gravity_panel": [Vector3(12.0, 0, 6.8), PI],
	"jukebox": [Vector3(-11.0, 0, 6.42), PI],
	"cake": [Vector3(0, 0.425, -0.6), 0.3],
	"bbq": [Vector3(-3.7, 0, 19.95), PI],   # beside the opening to the lawn, not in it
	"cooler": [Vector3(-5.05, 0, 20.4), PI],
	"woodpile": [Vector3(-8.9, 0, 11.6), PI / 2],
	"woodpile_lounge": [Vector3(-19.75, 0, -1.55), 0.0],   # left of the fireplace
	"marsh_stand": [Vector3(-3.55, 0, 15.0), PI / 2],
	"cornhole_a": [Vector3(0, -0.05, 24.5), 0.0],
	"cornhole_b": [Vector3(0, -0.05, 31.5), PI],
	"hot_tub": [Vector3(8.0, -0.05, 26.0), -PI / 2],   # steps face west, toward the cornhole
	# Patio speakers on stands, between the doorway and the columns, facing out.
	"speaker_l": [Vector3(-1.95, 0, 7.85), 0.0],
	"speaker_r": [Vector3(1.95, 0, 7.85), 0.0],
	"sky_panel": [Vector3(4.875, 0, 7.75), 0.0],   # in the first arch right of the back door, between the columns
	"sky_panel_upstairs": Upstairs.SKY_PANEL,   # in the upstairs hallway's end wall, by the arch onto the balcony
	# Yard speakers on the grass against the hedges, out of the games' way, each facing the
	# middle of the lawn (0, 30): the back corners, the west end by the patio, and the east side
	# past the hot tub's deck (clear of disc golf's tees and baskets).
	"speaker_yard_0": [Vector3(-12.0, -0.05, 37.15), atan2(12.0, -7.15)],
	"speaker_yard_1": [Vector3(12.0, -0.05, 37.15), atan2(-12.0, -7.15)],
	"speaker_yard_2": [Vector3(-12.05, -0.05, 23.0), atan2(12.05, 7.0)],
	"speaker_yard_3": [Vector3(12.05, -0.05, 30.2), atan2(-12.05, -0.2)],
	# And one by the steps down from the patio (the railing's gap is x -2.2..2.2 at z 21), east of
	# them, facing the lawn: its volume pops up as you pass.
	"speaker_yard_gate": [Vector3(2.75, -0.05, 21.42), atan2(-2.75, 4.6)],
	# Small speakers on the lounge mantel (its top is at y 1.375), between the vases and the
	# candlesticks, facing the room.
	"speaker_mantel_l": [Vector3(-20.13, 1.375, -0.73), PI / 2],
	"speaker_mantel_r": [Vector3(-20.13, 1.375, 0.73), PI / 2],
	"mantel_volume": [Vector3(-20.0, 1.7, 0), PI / 2],   # their controls, over the clock
	# Speakers in the games room ceiling (its underside is at y 4.5), clear of the light panels,
	# and their volume plate on the wall beside the door, facing in.
	"ceiling_speaker_0": [Vector3(-4.0, 4.5, -12.5), 0.0],
	"ceiling_speaker_1": [Vector3(4.0, 4.5, -12.5), 0.0],
	"ceiling_speaker_2": [Vector3(-4.0, 4.5, -21.5), 0.0],
	"ceiling_speaker_3": [Vector3(4.0, 4.5, -21.5), 0.0],
	"games_volume": [Vector3(2.1, 1.35, -7.2), PI],
	# Speakers in the secret room's ceiling (its underside is at y 3.6), one over each quarter,
	# clear of the pendant lamp in the middle; they're the lounge zone's.
	"secret_speaker_0": [Vector3(-19.25, 3.6, -9.6), 0.0],
	"secret_speaker_1": [Vector3(-15.75, 3.6, -9.6), 0.0],
	"secret_speaker_2": [Vector3(-19.25, 3.6, -14.4), 0.0],
	"secret_speaker_3": [Vector3(-15.75, 3.6, -14.4), 0.0],
	"hookah": [Upstairs.HOOKAH, 0.0],   # on the balcony over the patio door, between the chairs
	"pool": [POOL, WATER_Y],
}
## Which room a point is in (by floor area), for "where's my friend".
var rooms := {
	"Grand Hall": Rect2(-7, -7, 14, 14),
	"Game Room": Rect2(-14, -27, 28, 20),
	"Gym": Rect2(7, -7, 14, 14),
	"Lounge": Rect2(-21, -7, 14, 14),
	"Patio": Rect2(-10, 7, 20, 14),
	"Lawn": Rect2(-14, 21, 28, 16),
	"Secret Room": Rect2(-21, -17, 7, 10),
	"Stair Tower": Upstairs.TOWER_RECT,
}
var structure: Array[Node3D] = []
## Movable chairs for furniture.gd: [position, yaw, wood Material, seat Material].
var chairs: Array = []
var _floats: Array[Node3D] = []
## For the Debug page's switches (debug.gd): the string lights' bulbs, sockets, glows and two
## lights; the pool's water, floats and underwater light.
var string_lights: Array = []
var pool_nodes: Array = []
## The invisible wall round the pool that stops you walking in. main turns it off while you're
## in the air (so you can jump in) or in the pool, and back on once you're clear of it.
var pool_blocker: StaticBody3D
## The diving tower's three ladders (DiveTower.Ladder: the patio to the 6 ft deck, it to the
## 20 ft deck, the 20 ft walkway to the 40 ft deck), and its springboards (they flex, so they
## aren't merged).
var ladders: Array = []
var springboards: Node3D
## The facade's carving, which "Facade, cellar" off hides: its merged marble and accent meshes
## (columns, pilasters, mouldings, cornices, the pediment, the fan over the door) and the
## balusters (roof, balcony, niches), leaving the flat stone skin with its arches and the doorway.
var facade_detail: Array = []
## The secret room's books and bottles (secret_cellar.gd), which the same switch hides.
var cellar_detail: Array = []
## The secret room's glass desk (secret_desk.gd), for its guest's draw order (secret_guest.gd).
var secret_desk: MeshInstance3D
## The cellar's secret bottle (secret_cellar.gd), which turns to change the guest's outfit
## (secret_room.gd).
var secret_bottle: MeshInstance3D
## The Debug page's "Live art" off: every artwork shows its baked still, even in its room.
var art_still := false
var _t := 0.0
## The optical-illusion canvases: [MeshInstance3D, live ShaderMaterial, still material (once
## baked), rooms (Rect2) where the live one is drawn].
var _art: Array = []


func build() -> void:
	Kit.vis_layers = Kit.VIS_INDOOR
	_grand_hall()
	_game_room()
	_gym()
	_lounge()
	_secret_room()
	Upstairs.build_inside(self)
	Kit.vis_layers = Kit.VIS_OUTDOOR
	_patio()
	Upstairs.build_balcony(self)
	_pool()
	var tower := DiveTower.build(self)
	ladders = tower[0]
	springboards = tower[1]
	_string_lights()
	_grounds()
	Kit.vis_layers = Kit.VIS_INDOOR
	# One mesh per material per room: the Quest is limited by draw calls, not triangles.
	var skip: Array = _floats.duplicate()
	skip.append(springboards)
	for f in find_children("*", "Node3D", false, false):
		if f is Fire:
			skip.append(f)
	for a: Array in _art:
		skip.append(a[0])   # each has its own material anyway; kept so it can be switched
	# The hallway upstairs merges as two rooms (its run east to the arch apart), the way room_cull
	# sorts it: one mesh across both would be culled as the run south, out of sight of the arch.
	var merged := Kit.merge_static(self, skip, func(p: Vector3) -> String:
		var r := room_at(p)
		return r + " East" if r == "Upper Hall" and Upstairs.EAST_RECT.has_point(Vector2(p.x, p.z)) else r, structure)
	print("Mansion: merged %d meshes" % merged)
	# The facade's marble and accent (the secret room's little temple front shares them, so only
	# what's outside the back wall, z > 7).
	for n: Node in find_children("*", "GeometryInstance3D", true, false):
		var gi := n as GeometryInstance3D
		if gi.material_override in [Facade.marble, Facade.accent] and (gi.transform * gi.get_aabb()).position.z > 7.0:
			facade_detail.append(gi)
	_bake_art.call_deferred()


## Renders each optical illusion once into a small texture (256 px high, unshaded), for a cheap
## still material to show from other rooms: the procedural shader is costly per pixel, and the
## Grand Hall's are in view through the patio door from the whole back yard.
func _bake_art() -> void:
	var vps: Array[SubViewport] = []
	for a: Array in _art:
		var canvas: MeshInstance3D = a[0]
		var size: Vector2 = (canvas.mesh as QuadMesh).size
		var vp := SubViewport.new()
		vp.own_world_3d = true
		vp.size = Vector2i(roundi(256.0 * size.x / size.y), 256)
		vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		vp.debug_draw = Viewport.DEBUG_DRAW_UNSHADED
		var cam := Camera3D.new()
		cam.projection = Camera3D.PROJECTION_ORTHOGONAL
		cam.size = size.y
		cam.position = Vector3(0, 0, 1)
		vp.add_child(cam)
		var quad := MeshInstance3D.new()
		quad.mesh = canvas.mesh
		quad.material_override = a[1]
		vp.add_child(quad)
		add_child(vp)
		vps.append(vp)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	for i in vps.size():
		var img := vps[i].get_texture().get_image()
		vps[i].queue_free()
		if img == null or img.is_empty():
			continue
		img.generate_mipmaps()
		var still := StandardMaterial3D.new()
		still.albedo_texture = ImageTexture.create_from_image(img)
		still.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		still.roughness = 0.8
		_art[i][2] = still


## Live artworks only in the room you're in.
func _update_art() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var at := Vector2(cam.global_position.x, cam.global_position.z)
	for a: Array in _art:
		if a[2] == null:
			continue
		var live := art_live
		if not live and not art_still:
			for r: Rect2 in a[3]:
				live = live or r.has_point(at)
		var want: Material = a[1] if live else a[2]
		if (a[0] as MeshInstance3D).material_override != want:
			(a[0] as MeshInstance3D).material_override = want


## Every artwork live, wherever you are (for screenshots that compare the two).
var art_live := false


## How many artworks are drawn live right now, and how many there are.
func art_counts() -> Vector2i:
	var n := 0
	for a: Array in _art:
		n += 1 if (a[0] as MeshInstance3D).material_override == a[1] else 0
	return Vector2i(n, _art.size())


func set_structure_visible(on: bool) -> void:
	for n in structure:
		n.visible = on


func room_at(p: Vector3) -> String:
	var xz := Vector2(p.x, p.z)
	if (rooms["Stair Tower"] as Rect2).has_point(xz):
		return "Stair Tower"
	if p.y > Upstairs.TOP - 0.08 and Upstairs.in_hall(xz):
		return "Upper Hall"
	for rn: String in rooms:
		if (rooms[rn] as Rect2).has_point(Vector2(p.x, p.z)):
			return rn
	return "the grounds"


func _process(delta: float) -> void:
	_t += delta
	_update_art()
	for i in _floats.size():
		var f := _floats[i]
		f.position.y = WATER_Y + 0.02 + 0.015 * sin(_t * 1.3 + i * 2.0)
		f.rotation.y += delta * 0.05 * (1.0 if i % 2 == 0 else -1.0)
		f.rotation.x = 0.04 * sin(_t * 1.1 + i)


# ---------------------------------------------------------------- building blocks

func _s(n: Node3D) -> Node3D:
	structure.append(n)
	return n


## A room: floor, ceiling, four walls inset inside the bounds, baseboards, crown moulding and
## door casings. doors: side ("n", "s", "w", "e") -> centre coordinate along that wall, or a
## plain opening with no casing: Vector3(centre, width, height) (the secret room's).
## wainscot: optional material for a panelled lower metre of wall.
func _room(x0: float, x1: float, z0: float, z1: float, h: float, floor_m: Material, wall_m: Material, ceil_m: Material,
		trim_m: Material, doors: Dictionary, wainscot: Material = null) -> void:
	var cx := (x0 + x1) / 2.0
	var cz := (z0 + z1) / 2.0
	_s(Kit.add_box(self, Vector3(x1 - x0, 0.1, z1 - z0), Vector3(cx, -0.05, cz), floor_m, Kit.LAYER_STRUCTURE))
	if ceil_m:
		_s(Kit.add_box(self, Vector3(x1 - x0, 0.1, z1 - z0), Vector3(cx, h + 0.05, cz), ceil_m, Kit.LAYER_STRUCTURE))
	var t := WALL_T / 2.0
	_wall_x(z0 + t, x0, x1, h, wall_m, doors.get("n", null))
	_wall_x(z1 - t, x0, x1, h, wall_m, doors.get("s", null))
	_wall_z(x0 + t, z0 + WALL_T, z1 - WALL_T, h, wall_m, doors.get("w", null))
	_wall_z(x1 - t, z0 + WALL_T, z1 - WALL_T, h, wall_m, doors.get("e", null))
	# Trim along the inner faces: [side, inner face coordinate, inward direction].
	var ix0 := x0 + WALL_T
	var ix1 := x1 - WALL_T
	var iz0 := z0 + WALL_T
	var iz1 := z1 - WALL_T
	for side: Array in [["n", iz0, 1.0], ["s", iz1, -1.0], ["w", ix0, 1.0], ["e", ix1, -1.0]]:
		var along_x: bool = side[0] == "n" or side[0] == "s"
		var a0 := ix0 if along_x else iz0
		var a1 := ix1 if along_x else iz1
		var face: float = side[1]
		var dir: float = side[2]
		var door: Variant = doors.get(side[0], null)
		for piece: Array in _spans(a0, a1, h, door, DOOR_W + 0.22):
			if piece[2] > 0.0 or piece[1] - piece[0] < 0.05:
				continue
			var mid: float = (piece[0] + piece[1]) / 2.0
			var length: float = piece[1] - piece[0]
			if wainscot:
				_trim(along_x, mid, length, face + dir * 0.012, 0.5, 1.0, 0.024, wainscot)
				_trim(along_x, mid, length, face + dir * 0.03, 1.0, 0.05, 0.06, trim_m)
			_trim(along_x, mid, length, face + dir * 0.02, 0.07, 0.14, 0.04, trim_m)
		_trim(along_x, (a0 + a1) / 2.0, a1 - a0, face + dir * 0.04, h - 0.07, 0.14, 0.08, trim_m)
		# Door casing: wraps this room's half of the doorway, from the back of its wall to 4 cm
		# proud of it, and stands 1 cm into the opening so it hides the wall's cut ends (flush
		# faces flicker). The room next door cases its own half.
		if door != null and not door is Vector3:
			var d := float(door)
			var wall_c := face - dir * (WALL_T - 0.04) / 2.0
			for sx: float in [-1.0, 1.0]:
				var c := d + sx * (DOOR_W / 2.0 + 0.05)
				_trim(along_x, c, 0.12, wall_c, DOOR_H / 2.0 - 0.005, DOOR_H - 0.01, WALL_T + 0.04, trim_m)
			_trim(along_x, d, DOOR_W + 0.22, wall_c, DOOR_H + 0.06, 0.14, WALL_T + 0.04, trim_m)


## A trim strip: centred at `mid` along the wall, `depth` out from the wall line `at`.
func _trim(along_x: bool, mid: float, length: float, at: float, y: float, height: float, depth: float, m: Material) -> void:
	var size := Vector3(length, height, depth) if along_x else Vector3(depth, height, length)
	var pos := Vector3(mid, y, at) if along_x else Vector3(at, y, mid)
	_s(Kit.add_box(self, size, pos, m))


## Wall pieces between a0 and a1 (along the wall), height h, leaving a doorway centred at `door`.
func _spans(a0: float, a1: float, h: float, door: Variant, door_w := DOOR_W, door_h := DOOR_H) -> Array:
	if door == null:
		return [[a0, a1, 0.0, h]]
	if door is Vector3:
		door_w = door.y
		door_h = door.z
		door = door.x
	var d := float(door)
	return [[a0, d - door_w / 2.0, 0.0, h], [d + door_w / 2.0, a1, 0.0, h], [d - door_w / 2.0, d + door_w / 2.0, door_h, h]]


func _wall_x(z: float, x0: float, x1: float, h: float, m: Material, door: Variant, thick := WALL_T) -> void:
	for p: Array in _spans(x0, x1, h, door):
		if p[1] - p[0] > 0.01 and p[3] - p[2] > 0.01:
			_s(Kit.add_box(self, Vector3(p[1] - p[0], p[3] - p[2], thick), Vector3((p[0] + p[1]) / 2.0, (p[2] + p[3]) / 2.0, z), m, Kit.LAYER_STRUCTURE))


func _wall_z(x: float, z0: float, z1: float, h: float, m: Material, door: Variant, thick := WALL_T) -> void:
	for p: Array in _spans(z0, z1, h, door):
		if p[1] - p[0] > 0.01 and p[3] - p[2] > 0.01:
			_s(Kit.add_box(self, Vector3(thick, p[3] - p[2], p[1] - p[0]), Vector3(x, (p[2] + p[3]) / 2.0, (p[0] + p[1]) / 2.0), m, Kit.LAYER_STRUCTURE))


## Dashes along an arc on the floor plan (x, z): centre c, radius r, from angle a0 to a1, where
## angle a is the point c + (-cos a, sin a) * r. Each dash (dash long, gap between) is added to
## out as its centre line. The spacing is stretched a little so the arc starts and ends on a dash.
func _dashed_arc(out: Array, c: Vector2, r: float, a0: float, a1: float, dash: float, gap: float) -> void:
	var length := r * absf(a1 - a0)
	var n := maxi(1, roundi((length + gap) / (dash + gap)))
	var pitch := (length - dash) / maxf(n - 1, 1)
	for i in n:
		var pts := PackedVector2Array()
		for k in 5:
			var a := a0 + signf(a1 - a0) * (i * pitch + dash * k / 4.0) / r
			pts.append(c + Vector2(-cos(a), sin(a)) * r)
		out.append(pts)


## Dashes along a straight line from a to b on the floor plan, a dash at each end.
func _dashed_line(out: Array, a: Vector2, b: Vector2, dash: float, gap: float) -> void:
	var length := a.distance_to(b)
	var n := maxi(1, roundi((length + gap) / (dash + gap)))
	var pitch := (length - dash) / maxf(n - 1, 1)
	var d := (b - a).normalized()
	for i in n:
		out.append(PackedVector2Array([a + d * i * pitch, a + d * (i * pitch + dash)]))


## Flat strips (width w, facing up, 3.5 mm above the floor) along each line in lines (x, z).
func _flat_strips(lines: Array, w: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var up: Array[Vector3] = [Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP]
	for pts: PackedVector2Array in lines:
		for k in pts.size() - 1:
			# Sides from the direction at each end (averaged at the joins), so curves stay even.
			var side := func(j: int) -> Vector2:
				var d := pts[mini(j + 1, pts.size() - 1)] - pts[maxi(j - 1, 0)]
				return Vector2(-d.y, d.x).normalized() * w / 2.0
			var s0: Vector2 = side.call(k)
			var s1: Vector2 = side.call(k + 1)
			var q: Array[Vector3] = []
			for p: Vector2 in [pts[k] - s0, pts[k] + s0, pts[k + 1] + s1, pts[k + 1] - s1]:
				q.append(Vector3(p.x, 0.0035, p.y))
			Kit._tri(st, q, up, 0, 1, 2)
			Kit._tri(st, q, up, 0, 2, 3)
	return st.commit()


## A pivot node at pos turned by yaw, for building furniture in its own space (+z = front).
func _pivot(pos: Vector3, yaw: float) -> Node3D:
	var n := Node3D.new()
	n.position = pos
	n.rotation.y = yaw
	add_child(n)
	return n


## How far the floor at p (x, z) is below the ground for the pool: POOL_FLOOR in it, sloping down
## to DEEP_FLOOR in the deep end, 0 round it, and between the ladder's rails a ramp from the
## coping down to the pool's floor (eased at both ends), so walking that way takes you in or
## out. (In the deep end you float: main._float_feet.)
static func pool_floor(p: Vector2) -> float:
	var h := 0.0
	if POOL.has_point(p):
		h = lerpf(POOL_FLOOR, DEEP_FLOOR, clampf((p.y - DEEP_Z.x) / (DEEP_Z.y - DEEP_Z.x), 0.0, 1.0))
	var dz := absf(p.y - LADDER_Z)
	var x0 := POOL.position.x - LADDER_TOP
	var x1 := POOL.position.x + LADDER_FOOT
	if dz < LADDER_HALF + 0.1 and p.x > x0 and p.x < x1:
		var ramp := POOL_FLOOR * smoothstep(x0, x1, p.x)
		h = lerpf(h, ramp, 1.0 - smoothstep(LADDER_HALF, LADDER_HALF + 0.1, dz))
	return h


## Where the paving and the ground under it have no collider for your body, at the pool's ladder
## (x, z): climbing out, it reaches under the ground (the capsule starts 0.4 m over your feet).
static func ladder_notch() -> Rect2:
	return Rect2(POOL.position.x - LADDER_TOP - 0.25, LADDER_Z - LADDER_HALF - 0.1, LADDER_TOP + 0.25, 2.0 * LADDER_HALF + 0.2)


## An invisible collider (furniture layer, so balls and props bounce off it).
func _collider(parent: Node3D, size: Vector3, pos: Vector3, layer := Kit.LAYER_FURNITURE) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.collision_layer = layer
	b.collision_mask = 0
	b.position = pos
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	b.add_child(cs)
	parent.add_child(b)
	return b


## An invisible disc you can stand on (Kit.LAYER_STAND: only main's feet ray sees it), its top at
## top_y: a round table jumped onto. Boxes use Kit.add_stand.
func _stand_disc(center: Vector3, radius: float, top_y: float) -> void:
	Kit.add_stand(self, Vector3(0, 0.04, 0), Vector3(center.x, top_y, center.z), Vector3.ZERO, radius)


func _wood(color := Color("3b2618"), rough := 0.45) -> Material:
	return Kit.tmat(color, "grain", 2.0, rough)


func _fabric(color: Color) -> Material:
	return Kit.tmat(color, "fabric", 6.0, 0.95)


## A Chesterfield-style sofa facing +z turned by yaw: a wooden plinth on turned bun feet,
## rolled arms with brass nailheads down their fronts, a button-tufted back with a rolled top,
## piped seat cushions and throw pillows.
## wing makes an armchair with a tall wingback.
func _sofa(pos: Vector3, yaw: float, color: Color, length := 2.1, pillow := Color(0, 0, 0, 0), wing := false) -> void:
	var p := _pivot(pos, yaw)
	var frame := _fabric(color)
	var cushion := _fabric(color.lightened(0.08))
	var deep := _fabric(color.darkened(0.35))
	var wood := _wood(Color("2a1a10"), 0.35)
	var brass := Kit.mat(Color(0.8, 0.62, 0.3), 0.35, 0.7)
	var depth := 0.9
	var arm_w := 0.2
	var inner := length - 2.0 * arm_w
	# Plinth and feet.
	Kit.add_rbox(p, Vector3(length - 0.02, 0.07, depth - 0.02), Vector3(0, 0.115, 0), wood, 0.02)
	var foot := PackedVector2Array([Vector2(0.0, 0.0), Vector2(0.03, 0.0), Vector2(0.042, 0.025), Vector2(0.04, 0.05),
		Vector2(0.03, 0.07), Vector2(0.034, 0.08), Vector2(0.0, 0.08)])
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			Kit.add_lathe(p, foot, Vector3(sx * (length / 2.0 - 0.08), 0.0, sz * (depth / 2.0 - 0.08)), wood, 12)
	# Seat base (deck) and the back with tufting.
	Kit.add_rbox(p, Vector3(length - 0.04, 0.2, depth - 0.04), Vector3(0, 0.25, 0.0), frame, 0.05)
	var back_h := 0.95 if wing else 0.52
	var back_y := 0.35 + back_h / 2.0
	Kit.add_rbox(p, Vector3(inner + 0.02, back_h, 0.2), Vector3(0, back_y, -depth / 2.0 + 0.12), frame, 0.07, 0, Vector3(-0.07, 0, 0))
	Kit.add_cylinder(p, 0.085, inner + 0.08, Vector3(0, 0.35 + back_h + 0.0, -depth / 2.0 + 0.1), frame, 0, -1.0, 16, Vector3(0, 0, PI / 2))
	var rows := 3 if wing else 2
	var cols := maxi(2, int(inner / 0.17))
	for r in rows:
		for c in cols + (r % 2):
			var x := -inner / 2.0 + (c + (0.5 if r % 2 == 0 else 0.0) + 0.0) * inner / cols
			if absf(x) > inner / 2.0 - 0.04:
				continue
			var y := 0.62 + r * 0.15
			var z := -depth / 2.0 + 0.22 + (y - back_y) * -0.07
			Kit.add_sphere(p, 0.013, Vector3(x, y, z + 0.005), deep, 0, 6)
			# Pleat dimples between buttons.
			Kit.add_box(p, Vector3(0.006, 0.08, 0.006), Vector3(x, y - 0.075, z), deep, 0, Vector3(-0.07, 0, 0.6 if c % 2 == 0 else -0.6))
	if wing:
		for sx: float in [-1.0, 1.0]:
			Kit.add_rbox(p, Vector3(0.12, 0.5, 0.34), Vector3(sx * (inner / 2.0 + 0.02), 0.95, -depth / 2.0 + 0.27), frame, 0.06, 0,
				Vector3(0, sx * -0.25, 0))
	# Rolled arms.
	for sx: float in [-1.0, 1.0]:
		var ax := sx * (length / 2.0 - arm_w / 2.0)
		Kit.add_rbox(p, Vector3(arm_w - 0.02, 0.34, depth - 0.06), Vector3(ax, 0.48, 0.0), frame, 0.05)
		Kit.add_cylinder(p, arm_w / 2.0 + 0.02, depth - 0.04, Vector3(ax + sx * 0.015, 0.66, 0.0), frame, 0, -1.0, 16, Vector3(PI / 2, 0, 0))
		Kit.add_cylinder(p, arm_w / 2.0 + 0.005, 0.02, Vector3(ax + sx * 0.015, 0.66, depth / 2.0 - 0.01), _fabric(color.darkened(0.12)), 0, -1.0, 16, Vector3(PI / 2, 0, 0))
		for k in 7:
			Kit.add_sphere(p, 0.008, Vector3(ax + sx * 0.015, 0.36 + k * 0.045, depth / 2.0 - 0.012), brass, 0, 6)
	# Seat cushions with piping along the front.
	var seats := 1 if inner < 1.0 else (3 if inner > 1.9 else 2)
	var seat_w := inner / seats
	for i in seats:
		var x := -inner / 2.0 + seat_w * (i + 0.5)
		Kit.add_rbox(p, Vector3(seat_w - 0.015, 0.14, depth - 0.24), Vector3(x, 0.42, 0.08), cushion, 0.055)
		Kit.add_cylinder(p, 0.008, seat_w - 0.06, Vector3(x, 0.49, depth / 2.0 - 0.04), deep, 0, -1.0, 6, Vector3(0, 0, PI / 2))
	# Throw pillows on the longer ones.
	if length >= 1.6:
		var pc := pillow if pillow.a > 0.0 else color.lightened(0.45)
		for side: float in [-1.0, 1.0]:
			Kit.add_rbox(p, Vector3(0.38, 0.36, 0.12), Vector3(side * (inner / 2.0 - 0.2), 0.66, -0.2), _fabric(pc), 0.05, 0,
				Vector3(-0.3, side * 0.3, side * 0.1))
			Kit.add_sphere(p, 0.018, Vector3(side * (inner / 2.0 - 0.2), 0.68, -0.13), _fabric(pc.darkened(0.25)), 0, 8)
	_collider(p, Vector3(length, 0.5, depth), Vector3(0, 0.25, 0))


func _armchair(pos: Vector3, yaw: float, color: Color) -> void:
	_sofa(pos, yaw, color, 1.0, Color(0, 0, 0, 0), true)


## Table with a rounded wooden top, an apron and tapered legs.
func _table(pos: Vector3, size: Vector3, top: Material, legs: Material) -> void:
	Kit.add_rbox(self, Vector3(size.x, 0.05, size.z), pos + Vector3(0, size.y - 0.025, 0), top, 0.018, Kit.LAYER_FURNITURE)
	Kit.add_rbox(self, Vector3(size.x - 0.14, 0.08, size.z - 0.14), pos + Vector3(0, size.y - 0.09, 0), legs, 0.01)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			Kit.add_cylinder(self, 0.022, size.y - 0.05, pos + Vector3(sx * (size.x / 2.0 - 0.09), (size.y - 0.05) / 2.0, sz * (size.z / 2.0 - 0.09)),
				legs, 0, 0.032, 10)


## Dining-style chair facing +z.
func _chair(pos: Vector3, yaw: float, wood: Material, seat: Material) -> void:
	var p := _pivot(pos, yaw)
	Kit.add_rbox(p, Vector3(0.44, 0.06, 0.42), Vector3(0, 0.46, 0), seat, 0.02)
	for sx: float in [-0.18, 0.18]:
		for sz: float in [-0.17, 0.17]:
			Kit.add_cylinder(p, 0.017, 0.44, Vector3(sx, 0.22, sz), wood, 0, 0.014, 8)
		Kit.add_rbox(p, Vector3(0.035, 0.5, 0.035), Vector3(sx, 0.72, -0.19), wood, 0.012)
	Kit.add_rbox(p, Vector3(0.42, 0.16, 0.03), Vector3(0, 0.88, -0.19), wood, 0.012)
	Kit.add_rbox(p, Vector3(0.36, 0.05, 0.025), Vector3(0, 0.65, -0.19), wood, 0.01)


func _plant(pos: Vector3, size_k := 1.0) -> void:
	var s := size_k
	var pot := Kit.tmat(Color(0.62, 0.36, 0.25), "plaster", 3.0, 0.85)
	Kit.add_cylinder(self, 0.17 * s, 0.42 * s, pos + Vector3(0, 0.21 * s, 0), pot, Kit.LAYER_FURNITURE, 0.22 * s, 16)
	Kit.add_cylinder(self, 0.235 * s, 0.06 * s, pos + Vector3(0, 0.42 * s, 0), pot, 0, 0.235 * s, 16)
	Kit.add_cylinder(self, 0.2 * s, 0.02 * s, pos + Vector3(0, 0.425 * s, 0), Kit.mat(Color(0.18, 0.12, 0.08)), 0, -1.0, 14)
	# Stems and a crown of leaves (one MultiMesh).
	var rng := RandomNumberGenerator.new()
	rng.seed = int(pos.x * 100 + pos.z * 7)
	var xforms: Array[Transform3D] = []
	var colors: Array = []
	for i in 22:
		var a := rng.randf() * TAU
		var r := rng.randf_range(0.02, 0.3) * s
		var y := rng.randf_range(0.6, 1.4) * s
		var basis := Basis(Vector3.UP, a) * Basis(Vector3.RIGHT, rng.randf_range(-0.9, -0.2))
		basis = basis.scaled(Vector3(0.11, 0.02, 0.24) * s * rng.randf_range(0.8, 1.2))
		xforms.append(Transform3D(basis, pos + Vector3(cos(a) * r, y, sin(a) * r)))
		colors.append(Color(0.16, 0.42, 0.18).lerp(Color(0.3, 0.58, 0.24), rng.randf()))
	Kit.add_multimesh(self, Kit.sphere_mesh(1.0, 8), xforms, Kit.mm_mat(0.7), colors)
	var stems: Array = []
	for i in 5:
		var a := TAU * i / 5.0
		stems.append(PackedVector3Array([pos + Vector3(0, 0.44 * s, 0), pos + Vector3(cos(a) * 0.12 * s, 1.05 * s, sin(a) * 0.12 * s)]))
	var sm := MeshInstance3D.new()
	sm.mesh = Kit.tube_mesh(stems, 0.012 * s, 5)
	sm.material_override = Kit.mat(Color(0.25, 0.35, 0.15))
	sm.layers = Kit.vis_layers
	add_child(sm)


## A framed optical-illusion artwork (Illusions.INFO[kind]) hung on a wall, facing along +z
## turned by yaw: a moulded gold frame with a linen liner, a brass picture light above and a
## brass plaque with the title underneath.
## The live (procedural) artwork is only drawn while you're in one of the rooms named in live_in
## (default: the room it faces into); from anywhere else it shows a still picture of itself
## (see _bake_art).
func _painting(pos: Vector3, yaw: float, size: Vector2, kind: int, plaque := true, live_in: Array = []) -> void:
	var p := _pivot(pos, yaw)
	if live_in.is_empty():
		live_in = [room_at(pos + Vector3(sin(yaw), 0, cos(yaw)))]
	var gold := Kit.mat(Color(0.86, 0.66, 0.26), 0.32, 0.45)
	var gold_dark := Kit.mat(Color(0.6, 0.43, 0.15), 0.4, 0.4)
	var fw := 0.11
	# Frame: four mitred-looking rails (outer bead, cove, inner lip) round a linen liner.
	for side in 4:
		var horiz := side < 2
		var sgn := 1.0 if side % 2 == 0 else -1.0
		var length := size.x + fw * 2.0 if horiz else size.y
		var off := (size.y / 2.0 + fw / 2.0) * sgn if horiz else (size.x / 2.0 + fw / 2.0) * sgn
		var at := Vector3(0, off, 0) if horiz else Vector3(off, 0, 0)
		var dims := Vector3(length, fw, 0.06) if horiz else Vector3(fw, length, 0.06)
		Kit.add_rbox(p, dims, at + Vector3(0, 0, 0.03), gold, 0.025)
		var bead := Vector3(length, 0.022, 0.02) if horiz else Vector3(0.022, length, 0.02)
		var bead_at := at + (Vector3(0, -sgn * fw * 0.32, 0.065) if horiz else Vector3(-sgn * fw * 0.32, 0, 0.065))
		Kit.add_rbox(p, bead, bead_at, gold_dark, 0.008)
	Kit.add_box(p, Vector3(size.x + 0.02, size.y + 0.02, 0.02), Vector3(0, 0, 0.012), Kit.tmat(Color(0.9, 0.87, 0.8), "fabric", 10.0, 0.95))
	var canvas := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = size - Vector2(0.08, 0.08)
	canvas.mesh = qm
	canvas.material_override = Illusions.material(kind, qm.size.x / qm.size.y)
	canvas.position = Vector3(0, 0, 0.024)
	canvas.layers = Kit.vis_layers
	p.add_child(canvas)
	var where: Array[Rect2] = []
	for rn: String in live_in:
		where.append(rooms[rn])
	_art.append([canvas, canvas.material_override, null, where])
	# Picture light: a brass arm and a hood with a warm glowing strip.
	var brass := Kit.mat(Color(0.7, 0.55, 0.28), 0.25, 0.9)
	Kit.add_box(p, Vector3(0.05, 0.05, 0.04), Vector3(0, size.y / 2.0 + fw + 0.06, 0.02), brass)
	Kit.add_cylinder(p, 0.008, 0.16, Vector3(0, size.y / 2.0 + fw + 0.07, 0.1), brass, 0, -1.0, 6, Vector3(PI / 2 - 0.4, 0, 0))
	var hood_w := minf(size.x * 0.55, 0.9)
	Kit.add_cylinder(p, 0.035, hood_w, Vector3(0, size.y / 2.0 + fw + 0.03, 0.18), brass, 0, -1.0, 12, Vector3(0, 0, PI / 2))
	Kit.add_box(p, Vector3(hood_w - 0.02, 0.012, 0.03), Vector3(0, size.y / 2.0 + fw + 0.0, 0.18), Kit.mat(Color(1.0, 0.9, 0.7), 0.5, 0.0, 3.0))
	if plaque:
		var info: Array = Illusions.INFO[kind]
		var py := -size.y / 2.0 - fw - 0.13
		Kit.add_rbox(p, Vector3(0.62, 0.13, 0.015), Vector3(0, py, 0.008), Kit.mat(Color(0.82, 0.68, 0.38), 0.35, 0.15), 0.006)
		Kit.add_label(p, info[0], 0.034, Vector3(0, py + 0.025, 0.017), 0.0, Color(0.12, 0.08, 0.03))
		var cap := Kit.add_label(p, info[1], 0.019, Vector3(0, py - 0.028, 0.017), 0.0, Color(0.15, 0.1, 0.05))
		cap.width = 0.58 / cap.pixel_size
		cap.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


## A glowing window (it shows daylight; you can't see through it).
func _window(pos: Vector3, yaw: float, size: Vector2, glow := Color(0.75, 0.88, 1.0)) -> void:
	var p := _pivot(pos, yaw)
	Kit.add_box(p, Vector3(size.x, size.y, 0.03), Vector3.ZERO, Kit.flat(glow))
	var frame := Kit.mat(Color(0.95, 0.94, 0.9), 0.5)
	Kit.add_rbox(p, Vector3(size.x + 0.24, 0.07, 0.14), Vector3(0, -size.y / 2.0 - 0.05, 0.05), frame, 0.02)
	Kit.add_rbox(p, Vector3(size.x + 0.16, 0.09, 0.06), Vector3(0, size.y / 2.0, 0.02), frame, 0.02)
	Kit.add_box(p, Vector3(0.05, size.y, 0.05), Vector3(0, 0, 0.02), frame)
	Kit.add_box(p, Vector3(size.x, 0.04, 0.05), Vector3(0, 0, 0.02), frame)
	for side: float in [-1.0, 1.0]:
		Kit.add_rbox(p, Vector3(0.09, size.y + 0.04, 0.06), Vector3(side * size.x / 2.0, 0, 0.02), frame, 0.02)


func _sign(pos: Vector3, yaw: float, text: String, height := 0.22, color := Color(0.95, 0.85, 0.55)) -> Label3D:
	return Kit.add_label(self, text, height, pos, yaw, color)


func _floor_lamp(pos: Vector3, color := Color(1.0, 0.82, 0.6)) -> void:
	var metal := Kit.mat(Color(0.65, 0.5, 0.25), 0.35, 0.85)
	Kit.add_cylinder(self, 0.16, 0.03, pos + Vector3(0, 0.015, 0), metal, 0, 0.12, 20)
	Kit.add_cylinder(self, 0.013, 1.5, pos + Vector3(0, 0.77, 0), metal, 0, -1.0, 8)
	Kit.add_cylinder(self, 0.24, 0.3, pos + Vector3(0, 1.6, 0), Kit.tmat(color, "fabric", 8.0, 0.9), 0, 0.15, 20)
	Kit.add_sphere(self, 0.05, pos + Vector3(0, 1.52, 0), Kit.mat(color, 0.5, 0.0, 3.0), 0, 8)
	Kit.omni(self, pos + Vector3(0, 1.5, 0), color, 0.8, 5.0)


## A small table lamp standing on something at `pos`.
func _table_lamp(pos: Vector3, color := Color(1.0, 0.85, 0.65)) -> void:
	Kit.add_sphere(self, 0.09, pos + Vector3(0, 0.12, 0), Kit.mat(Color(0.2, 0.32, 0.45), 0.2, 0.2), 0, 14)
	Kit.add_cylinder(self, 0.01, 0.2, pos + Vector3(0, 0.3, 0), Kit.mat(Color(0.7, 0.55, 0.3), 0.3, 0.8), 0, -1.0, 6)
	Kit.add_cylinder(self, 0.16, 0.2, pos + Vector3(0, 0.45, 0), Kit.tmat(color.lightened(0.3), "fabric", 8.0, 0.9), 0, 0.1, 18)
	Kit.add_sphere(self, 0.035, pos + Vector3(0, 0.4, 0), Kit.mat(color, 0.5, 0.0, 3.0), 0, 8)


func _column(pos: Vector3, h: float, m: Material) -> void:
	Kit.add_rbox(self, Vector3(0.72, 0.3, 0.72), pos + Vector3(0, 0.15, 0), m, 0.03, Kit.LAYER_STRUCTURE)
	Kit.add_cylinder(self, 0.31, 0.1, pos + Vector3(0, 0.35, 0), m, 0, 0.27, 24)
	Kit.add_cylinder(self, 0.25, h - 0.8, pos + Vector3(0, h / 2.0, 0), m, Kit.LAYER_STRUCTURE, 0.23, 24)
	Kit.add_cylinder(self, 0.25, 0.1, pos + Vector3(0, h - 0.35, 0), m, 0, 0.31, 24)
	Kit.add_rbox(self, Vector3(0.72, 0.3, 0.72), pos + Vector3(0, h - 0.15, 0), m, 0.03)


## A row of books on one of the lounge's bookshelves (0 west, 1 the secret door, 2 east; row 0
## the bottom), in the shelf's own frame: spines facing +z, leaving a gap at each BOOK_SLOTS spot
## in that row. base turns them into the frame the MultiMesh is in.
static func row_books(base: Transform3D, shelf_i: int, row: int, rng: RandomNumberGenerator, xforms: Array[Transform3D], colors: Array) -> void:
	var gaps: Array = []
	for s: Array in BOOK_SLOTS:
		if s[0] == shelf_i and s[1] == row:
			gaps.append(float(s[2]))
	gaps.sort()
	var x0 := -0.92
	var y := 0.12 + row * 0.68
	for g: float in gaps:
		_fill_books(base, x0, g - SLOT_GAP / 2.0, y, rng, xforms, colors)
		x0 = g + SLOT_GAP / 2.0
	_fill_books(base, x0, 0.92, y, rng, xforms, colors)


## Books from x0 to x1 on a shelf top at y (spines facing +z), none past x1, and none leaning
## near either end (into a gap, or out past the shelf's side).
static func _fill_books(base: Transform3D, x0: float, x1: float, y: float, rng: RandomNumberGenerator, xforms: Array[Transform3D], colors: Array) -> void:
	var palette := [Color("8c2f39"), Color("2f5fa8"), Color("e9b23b"), Color("2f9d62"), Color("efe7da"), Color("5a2340"),
		Color("1f3b5a"), Color("7a5230"), Color("3d6b5e")]
	var x := x0
	while true:
		var w := rng.randf_range(0.025, 0.06)
		if x + w > x1:
			break
		var h := rng.randf_range(0.24, 0.36)
		var lean := 0.0
		if rng.randf() < 0.1 and x - x0 > 0.12 and x1 - x > 0.12:
			lean = rng.randf_range(-0.25, 0.25)
		var basis := Basis(Vector3.BACK, lean).scaled(Vector3(w, h, rng.randf_range(0.2, 0.26)))
		xforms.append(base * Transform3D(basis, Vector3(x + w / 2.0, y + h / 2.0, 0.0)))
		colors.append((palette[rng.randi() % palette.size()] as Color).darkened(rng.randf_range(0.0, 0.3)))
		x += w + 0.003
		if rng.randf() < 0.05:
			x += 0.12


## Where on a lounge bookshelf a book of height h stands at a BOOK_SLOTS spot, in the shelf's frame.
static func slot_local(slot: Array, h: float) -> Transform3D:
	return Transform3D(Basis.IDENTITY, Vector3(slot[2], 0.1 + int(slot[1]) * 0.68 + 0.0175 + h / 2.0 + 0.001, 0.0))


# ---------------------------------------------------------------- rooms
# Inner wall faces sit WALL_T inside each room's bounds (e.g. the hall's are at ±6.8), so
# things hung on walls go about 0.03 in front of that.

func _grand_hall() -> void:
	var marble := Kit.tmat(Color("e6ded2"), "tiles", 0.25, 0.22)
	var wall := Kit.tmat(Color("efe7da"), "plaster", 0.5, 0.9)
	var ceiling := Kit.tmat(Color("f6f1e8"), "plaster", 0.5, 0.9)
	var trim := Kit.mat(Color("faf7f0"), 0.5)
	_room(-7, 7, -7, 7, 6.0, marble, wall, ceiling, trim, {"n": 0.0, "s": 0.0, "w": 0.0, "e": 0.0})
	# Floor pattern: a dark marble border and a big rug with a border.
	var dark := Kit.tmat(Color("5f544a"), "tiles", 0.5, 0.22)
	for z: float in [-5.6, 5.6]:
		Kit.add_box(self, Vector3(11.2, 0.01, 0.25), Vector3(0, 0.005, z), dark)
	for x: float in [-5.6, 5.6]:
		Kit.add_box(self, Vector3(0.25, 0.01, 11.2), Vector3(x, 0.005, 0), dark)
	Kit.add_rbox(self, Vector3(6.0, 0.014, 4.2), Vector3(0, 0.007, -0.6), Kit.tmat(Color("6d1a27"), "carpet", 3.0, 1.0), 0.006)
	Kit.add_rbox(self, Vector3(5.5, 0.016, 3.7), Vector3(0, 0.008, -0.6), Kit.tmat(Color("9a2b3a"), "carpet", 3.0, 1.0), 0.006)
	Kit.add_box(self, Vector3(5.0, 0.02, 3.2), Vector3(0, 0.01, -0.6), Kit.tmat(Color("a8354a"), "carpet", 3.0, 1.0))
	var gold := Kit.mat(Color("c9a227"), 0.35, 0.8)
	for x: float in [-5.4, 5.4]:
		for z: float in [-5.4, 5.4]:
			_column(Vector3(x, 0, z), 6.0, Kit.tmat(Color("f2ede4"), "plaster", 1.0, 0.4))
	# Sofas facing each other round a coffee table (the cake sits on it), side tables and lamps.
	_sofa(Vector3(0, 0, -2.4), 0.0, Color("2f4a6d"), 2.1, Color("d9b45a"))
	_sofa(Vector3(0, 0, 1.2), PI, Color("2f4a6d"), 2.1, Color("d9b45a"))
	_armchair(Vector3(-2.3, 0, -0.6), PI / 2, Color("7a5230"))
	_armchair(Vector3(2.3, 0, -0.6), -PI / 2, Color("7a5230"))
	var walnut := _wood(Color("3a2518"), 0.35)
	_table(Vector3(0, 0, -0.6), Vector3(1.4, 0.42, 0.8), walnut, walnut)
	for x: float in [-1.45, 1.45]:
		_table(Vector3(x, 0, -2.45), Vector3(0.45, 0.55, 0.45), walnut, walnut)
		_table_lamp(Vector3(x, 0.55, -2.45))
	# Chandelier: arms out to candle bulbs, each with a glow.
	Kit.add_cylinder(self, 0.02, 1.2, Vector3(0, 5.4, 0), gold, 0, -1.0, 8)
	Kit.add_cylinder(self, 0.18, 0.3, Vector3(0, 4.75, 0), gold, 0, 0.08, 16)
	var arms: Array = []
	var bulbs: Array[Transform3D] = []
	for i in 8:
		var a := TAU * i / 8.0
		var tip := Vector3(cos(a) * 0.7, 4.85, sin(a) * 0.7)
		arms.append(PackedVector3Array([Vector3(0, 4.7, 0), Vector3(cos(a) * 0.35, 4.62, sin(a) * 0.35), tip - Vector3(0, 0.08, 0), tip]))
		Kit.add_cylinder(self, 0.04, 0.04, tip, gold, 0, 0.05, 10)
		Kit.add_cylinder(self, 0.015, 0.1, tip + Vector3(0, 0.07, 0), Kit.mat(Color(0.98, 0.97, 0.93)), 0, -1.0, 6)
		bulbs.append(Transform3D(Basis.IDENTITY.scaled(Vector3(0.8, 1.3, 0.8)), tip + Vector3(0, 0.15, 0)))
	var am := MeshInstance3D.new()
	am.mesh = Kit.tube_mesh(arms, 0.014, 6)
	am.material_override = gold
	am.layers = Kit.vis_layers
	add_child(am)
	Kit.add_multimesh(self, Kit.sphere_mesh(0.03, 8), bulbs, Kit.mat(Color(1.0, 0.85, 0.55), 0.5, 0.0, 4.0))
	var halos: Array[Transform3D] = []
	for b in bulbs:
		halos.append(Transform3D(Basis.IDENTITY, b.origin))
	Kit.add_multimesh(self, Kit.sphere_mesh(0.14, 12), halos, Kit.halo_mat(Color(1.0, 0.75, 0.4), 0.6))
	# Crystals: garlands of beads swagged between the arms and an inner ring, a prism drop
	# under every arm, and a tiered cascade with a crystal ball at the bottom.
	var beads: Array[Transform3D] = []
	var drops: Array[Transform3D] = []
	for i in 8:
		var a0 := TAU * i / 8.0
		var a1 := TAU * (i + 1) / 8.0
		var t0 := Vector3(cos(a0) * 0.7, 4.8, sin(a0) * 0.7)
		var t1 := Vector3(cos(a1) * 0.7, 4.8, sin(a1) * 0.7)
		for q: Vector3 in Kit.catenary(t0, t1, 0.16, 11):
			beads.append(Transform3D(Basis.IDENTITY, q))
		for q: Vector3 in Kit.catenary(Vector3(0, 4.66, 0), t0 - Vector3(0, 0.1, 0), 0.12, 7):
			beads.append(Transform3D(Basis.IDENTITY, q))
		for k in 3:
			drops.append(Transform3D(Basis.IDENTITY.scaled(Vector3(0.022, 0.06, 0.022)), t0 - Vector3(0, 0.16 + k * 0.1, 0)))
	for tier in 3:
		var r := 0.28 - tier * 0.08
		var y := 4.45 - tier * 0.16
		for k in 12 - tier * 3:
			var a := TAU * k / (12 - tier * 3) + tier * 0.3
			drops.append(Transform3D(Basis.IDENTITY.scaled(Vector3(0.02, 0.07, 0.02)), Vector3(cos(a) * r, y, sin(a) * r)))
			for j in 3:
				beads.append(Transform3D(Basis.IDENTITY, Vector3(cos(a) * r, y + 0.07 + j * 0.035, sin(a) * r)))
	var crystal := Kit.mat(Color(0.93, 0.96, 1.0), 0.05, 0.5, 0.25)
	Kit.add_multimesh(self, Kit.sphere_mesh(0.012, 6), beads, crystal)
	Kit.add_multimesh(self, Kit.sphere_mesh(1.0, 4), drops, crystal)
	Kit.add_sphere(self, 0.06, Vector3(0, 3.95, 0), crystal, 0, 12)
	Kit.add_cylinder(self, 0.012, 0.1, Vector3(0, 4.05, 0), gold, 0, -1.0, 6)
	Kit.omni(self, Vector3(0, 4.4, 0), Color(1.0, 0.9, 0.75), 2.2, 13.0)
	Kit.omni(self, Vector3(0, 2.6, 5.0), Color(1.0, 0.92, 0.8), 0.7, 7.0)
	# Plants, paintings and windows.
	for p: Vector3 in [Vector3(-6.2, 0, -6.2), Vector3(6.2, 0, -6.2), Vector3(-6.2, 0, 6.2), Vector3(6.2, 0, 6.2)]:
		_plant(p, 1.2)
	# Six optical-illusion artworks, each one different.
	_painting(Vector3(-3.8, 2.5, -6.77), 0.0, Vector2(2.1, 1.5), 0)
	_painting(Vector3(3.8, 2.5, -6.77), 0.0, Vector2(1.6, 1.6), 3)
	_painting(Vector3(-6.77, 2.5, -3.8), PI / 2, Vector2(2.0, 1.4), 1)
	_painting(Vector3(-6.77, 2.5, 3.8), PI / 2, Vector2(1.5, 1.5), 8)
	_painting(Vector3(6.77, 2.5, -3.8), -PI / 2, Vector2(1.6, 1.6), 6)
	_painting(Vector3(6.77, 2.5, 3.8), -PI / 2, Vector2(2.0, 1.4), 2)
	_window(Vector3(-3.8, 2.6, 6.77), PI, Vector2(1.6, 2.2), Color(1.0, 0.82, 0.62))
	_window(Vector3(3.8, 2.6, 6.77), PI, Vector2(1.6, 2.2), Color(1.0, 0.82, 0.62))
	# Signs over the doorways, and the name.
	_sign(Vector3(0, 3.45, -6.76), 0.0, "GAME ROOM")
	_sign(Vector3(-6.76, 3.45, 0), PI / 2, "LOUNGE")
	_sign(Vector3(6.76, 3.45, 0), -PI / 2, "GYM")
	_sign(Vector3(0, 3.45, 6.76), PI, "PATIO + BACKYARD")
	var title := _sign(Vector3(0, 4.9, -6.76), 0.0, NAME, 0.42, Color(0.95, 0.75, 0.25))
	title.outline_size = 10
	title.outline_modulate = Color(0.3, 0.18, 0.05)
	# A welcome board facing the spawn spot.
	var board := _pivot(Vector3(-2.3, 0, 3.0), 0.75)
	Kit.add_rbox(board, Vector3(0.05, 1.1, 0.05), Vector3(0, 0.55, -0.02), _wood(Color(0.2, 0.15, 0.1)), 0.015)
	Kit.add_rbox(board, Vector3(1.36, 0.92, 0.05), Vector3(0, 1.45, -0.005), gold, 0.02)
	Kit.add_box(board, Vector3(1.28, 0.84, 0.04), Vector3(0, 1.45, 0.01), Kit.mat(Color(0.14, 0.18, 0.24), 0.6))
	var help := Kit.add_label(board, "WELCOME TO %s!\n\nLeft stick:  walk     Right stick:  turn\nGrip:  grab things     Trigger:  press buttons\nY / Menu button:  menu (room code, travel, voice)\n\nOut back: fire pit, BBQ, pool, hot tub, cornhole, music.\nTry the cake on the table..." % NAME, 0.042, Vector3(0, 1.45, 0.045))
	help.width = 1.2 / help.pixel_size
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


const CARPET_SHADER := """
shader_type spatial;
// Arcade carpet: neon shapes (rings, triangles, zigzags, dots) scattered on black.
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
varying vec3 wpos;
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec2 p = wpos.xz * 2.2;
	float fw = length(fwidth(p));
	vec3 col = vec3(0.02, 0.015, 0.04);
	float glow = 0.0;
	vec3 neon = vec3(0.0);
	for (int k = 0; k < 2; k++) {
		vec2 q = p + float(k) * vec2(0.37, 0.71);
		vec2 cell = floor(q);
		vec2 f = fract(q) - 0.5;
		float h = hash(cell + float(k) * 17.0);
		float h2 = hash(cell + 3.7);
		vec3 c = 0.5 + 0.5 * cos(6.2831 * (h2 + vec3(0.0, 0.33, 0.67)));
		c = normalize(c + 0.05) * 1.1;
		float ang = h * 6.2831;
		vec2 r = vec2(cos(ang) * f.x - sin(ang) * f.y, sin(ang) * f.x + cos(ang) * f.y);
		float d;
		if (h < 0.3) { d = abs(length(r) - 0.22) - 0.035; }
		else if (h < 0.55) { vec2 a = abs(r); d = max(a.x * 0.866 + r.y * 0.5, -r.y) - 0.16; d = abs(d) - 0.03; }
		else if (h < 0.8) { d = abs(r.y - 0.08 * sin(r.x * 28.0)) - 0.025; d = max(d, abs(r.x) - 0.32); }
		else { d = length(r) - 0.07; }
		float m = 1.0 - smoothstep(0.0, max(0.015, fw * 0.6), d);
		neon = mix(neon, c, m);
		glow = max(glow, m);
	}
	// Far away the shapes would shimmer: fade to their average colour.
	float fade = smoothstep(0.05, 0.15, fw);
	glow = mix(glow, 0.0, fade);
	neon = mix(neon, vec3(0.6, 0.55, 0.75), fade);
	ALBEDO = mix(col, neon * 0.8, glow);
	EMISSION = neon * glow * 0.4;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
"""


func _game_room() -> void:
	# The arcade: a big dark hall (28 x 20 m) with a neon carpet, neon tubes and the bar.
	var carpet := ShaderMaterial.new()
	carpet.shader = Shader.new()
	carpet.shader.code = CARPET_SHADER
	var wall := Kit.tmat(Color("1b1530"), "plaster", 0.5, 0.9)
	var ceiling := Kit.mat(Color("0c0b14"), 0.9)
	_room(-14, 14, -27, -7, 4.5, carpet, wall, ceiling, Kit.mat(Color("0a0a12"), 0.5), {"s": 0.0})
	# Neon tubes along the walls (two colours), and ceiling light panels.
	var cyan := Kit.flat(Color(0.2, 0.95, 1.0))
	var pink := Kit.flat(Color(1.0, 0.25, 0.75))
	var tube := func(a: Vector3, b: Vector3, m: Material) -> void:
		var mi := MeshInstance3D.new()
		mi.mesh = Kit.tube_mesh([PackedVector3Array([a, b])], 0.018, 6)
		mi.material_override = m
		mi.layers = Kit.vis_layers
		add_child(mi)
	for y: Array in [[4.0, cyan], [2.4, pink]]:
		tube.call(Vector3(-13.75, y[0], -26.75), Vector3(13.75, y[0], -26.75), y[1])
		tube.call(Vector3(-13.75, y[0], -26.75), Vector3(-13.75, y[0], -7.25), y[1])
		tube.call(Vector3(13.75, y[0], -26.75), Vector3(13.75, y[0], -7.25), y[1])
		tube.call(Vector3(-13.75, y[0], -7.25), Vector3(-1.4, y[0], -7.25), y[1])
		tube.call(Vector3(1.4, y[0], -7.25), Vector3(13.75, y[0], -7.25), y[1])
	var panel := Kit.flat(Color(0.75, 0.78, 0.95))
	for x: float in [-8.0, 0.0, 8.0]:
		for z: float in [-11.5, -17.0, -22.5]:
			Kit.add_box(self, Vector3(1.6, 0.03, 0.5), Vector3(x, 4.47, z), panel)
	var title := _sign(Vector3(0, 3.35, -26.76), 0.0, "WORLDWIDE ARCADE", 0.6, Color(1.0, 0.3, 0.85))
	title.outline_size = 24
	title.outline_modulate = Color(1.0, 0.1, 0.6, 0.35)
	var sub := _sign(Vector3(0, 2.85, -26.76), 0.0, "★  HIGH SCORES  ·  NO QUARTERS NEEDED  ★", 0.16, Color(0.3, 0.95, 1.0))
	sub.outline_size = 12
	sub.outline_modulate = Color(0.1, 0.6, 1.0, 0.3)
	# Optical illusions with an arcade feel.
	_painting(Vector3(-6.0, 2.2, -7.23), PI, Vector2(1.5, 1.5), 14)
	_painting(Vector3(6.0, 2.2, -7.23), PI, Vector2(2.0, 1.0), 15)
	_painting(Vector3(-9.0, 3.0, -26.77), 0.0, Vector2(1.6, 1.1), 10)
	_painting(Vector3(13.77, 2.3, -22.0), -PI / 2, Vector2(1.5, 1.2), 5)
	_bar()
	# High-top tables with neon-ringed tops and chrome stools in the middle of the hall.
	var chrome := Kit.mat(Color(0.82, 0.84, 0.88), 0.15, 0.7)
	var top := Kit.mat(Color(0.05, 0.05, 0.07), 0.15, 0.3)
	for t: Array in [[Vector3(-2.6, 0, -17.2), Color(0.2, 0.95, 1.0)], [Vector3(2.6, 0, -17.2), Color(1.0, 0.25, 0.75)],
			[Vector3(0.0, 0, -20.6), Color(1.0, 0.8, 0.2)]]:
		var c: Vector3 = t[0]
		Kit.add_cylinder(self, 0.3, 0.03, c + Vector3(0, 0.015, 0), chrome, 0, 0.26, 24)
		Kit.add_cylinder(self, 0.04, 1.05, c + Vector3(0, 0.55, 0), chrome, Kit.LAYER_FURNITURE, -1.0, 12)
		Kit.add_cylinder(self, 0.4, 0.04, c + Vector3(0, 1.08, 0), top, Kit.LAYER_FURNITURE, -1.0, 32)
		_stand_disc(c, 0.4, 1.1)   # jump up and stand on it
		var ring := MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 0.392
		tm.outer_radius = 0.412
		tm.rings = 40
		tm.ring_segments = 6
		ring.mesh = tm
		ring.material_override = Kit.flat(t[1])
		ring.position = c + Vector3(0, 1.08, 0)
		ring.layers = Kit.vis_layers
		add_child(ring)
		for k in 3:
			var a := TAU * k / 3.0 + 0.4
			_stool(c + Vector3(cos(a), 0, sin(a)) * 0.68, _fabric(t[1].darkened(0.45)))
	# A sofa and a table for watching.
	_sofa(Vector3(4.5, 0, -7.75), PI, Color("4b2a6b"), 2.1, Color("2ed6d6"))
	_sofa(Vector3(-4.5, 0, -7.75), PI, Color("4b2a6b"), 2.1, Color("ff6fb5"))
	for x: float in [-8.0, 0.0, 8.0]:
		for z: float in [-12.0, -21.5]:
			Kit.omni(self, Vector3(x, 4.1, z), Color(0.85, 0.85, 1.0), 1.0, 9.0)


## A chrome bar stool: round base, column, foot ring, padded seat.
func _stool(p: Vector3, seat: Material) -> void:
	var chrome := Kit.mat(Color(0.82, 0.84, 0.88), 0.15, 0.7)
	Kit.add_cylinder(self, 0.22, 0.025, p + Vector3(0, 0.0125, 0), chrome, 0, 0.18, 20)
	Kit.add_cylinder(self, 0.028, 0.72, p + Vector3(0, 0.37, 0), chrome, Kit.LAYER_FURNITURE, -1.0, 10)
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.15
	tm.outer_radius = 0.17
	ring.mesh = tm
	ring.material_override = chrome
	ring.position = p + Vector3(0, 0.3, 0)
	ring.layers = Kit.vis_layers
	add_child(ring)
	Kit.add_cylinder(self, 0.2, 0.09, p + Vector3(0, 0.77, 0), seat, 0, 0.21, 20)
	Kit.add_cylinder(self, 0.205, 0.02, p + Vector3(0, 0.72, 0), chrome, 0, -1.0, 20)


## The arcade bar along the west wall: a curved-front counter with a lit strip, a polished top
## with taps, a mirrored back bar with glowing shelves of bottles, and chrome stools.
func _bar() -> void:
	var z0 := -21.0
	var z1 := -13.0
	var zc := (z0 + z1) / 2.0
	var length := z1 - z0
	var front_x := -11.9
	var wood := _wood(Color("2a1810"), 0.35)
	var chrome := Kit.mat(Color(0.82, 0.84, 0.88), 0.15, 0.7)
	var black := Kit.mat(Color(0.03, 0.03, 0.04), 0.3, 0.2)
	# Counter body with vertical panels, a foot rail, a glowing strip and a granite top.
	Kit.add_rbox(self, Vector3(0.6, 1.05, length), Vector3(front_x - 0.3, 0.525, zc), wood, 0.03, Kit.LAYER_FURNITURE)
	for i in int(length / 0.8):
		Kit.add_rbox(self, Vector3(0.02, 0.8, 0.7), Vector3(front_x + 0.005, 0.5, z0 + 0.4 + i * 0.8), Kit.tmat(Color("3d2416"), "grain", 3.0, 0.3), 0.01)
	Kit.add_box(self, Vector3(0.02, 0.03, length), Vector3(front_x + 0.02, 0.95, zc), Kit.flat(Color(1.0, 0.35, 0.8)))
	Kit.add_cylinder(self, 0.025, length, Vector3(front_x + 0.2, 0.22, zc), chrome, 0, -1.0, 12, Vector3(PI / 2, 0, 0))
	for i in 6:
		Kit.add_cylinder(self, 0.012, 0.2, Vector3(front_x + 0.1, 0.22, z0 + 0.5 + i * 1.4), chrome, 0, -1.0, 6, Vector3(0, 0, PI / 2))
	var granite := Kit.tmat(Color(0.12, 0.12, 0.14), "pavers", 3.0, 0.12)
	Kit.add_rbox(self, Vector3(0.8, 0.06, length + 0.1), Vector3(front_x - 0.28, 1.08, zc), granite, 0.025)
	_collider(self, Vector3(0.8, 0.04, length + 0.1), Vector3(front_x - 0.28, 1.09, zc), Kit.LAYER_STAND)   # to jump up and stand on
	# Beer taps and a tray of glasses.
	for i in 4:
		var tz := z0 + 0.6 + i * 0.3
		Kit.add_cylinder(self, 0.025, 0.35, Vector3(front_x - 0.5, 1.28, tz), chrome, 0, -1.0, 10)
		Kit.add_cylinder(self, 0.012, 0.12, Vector3(front_x - 0.43, 1.42, tz), chrome, 0, -1.0, 8, Vector3(0, 0, PI / 2))
		Kit.add_rbox(self, Vector3(0.03, 0.12, 0.03), Vector3(front_x - 0.37, 1.5, tz), Kit.mat([Color(0.85, 0.15, 0.15), Color(0.95, 0.8, 0.2),
			Color(0.15, 0.4, 0.85), Color(0.1, 0.6, 0.3)][i], 0.4), 0.01)
	# Back bar on the wall: a dark mirror, three glass shelves lit from below, rows of bottles.
	var wall_x := -13.78
	Kit.add_box(self, Vector3(0.03, 1.7, length - 1.0), Vector3(wall_x + 0.02, 2.05, zc), Kit.mat(Color(0.25, 0.27, 0.32), 0.05, 0.9))
	Kit.add_rbox(self, Vector3(0.5, 0.9, length - 0.6), Vector3(wall_x + 0.25, 0.45, zc), wood, 0.02, Kit.LAYER_FURNITURE)
	Kit.add_rbox(self, Vector3(0.52, 0.04, length - 0.5), Vector3(wall_x + 0.26, 0.92, zc), granite, 0.01)
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var bottle_x: Array[Transform3D] = []
	var bottle_c: Array = []
	var neck_x: Array[Transform3D] = []
	var palette := [Color(0.15, 0.45, 0.2), Color(0.6, 0.32, 0.08), Color(0.85, 0.85, 0.9), Color(0.45, 0.08, 0.12),
		Color(0.2, 0.35, 0.7), Color(0.9, 0.7, 0.25), Color(0.05, 0.05, 0.06)]
	for s in 3:
		var y := 1.35 + s * 0.45
		Kit.add_box(self, Vector3(0.24, 0.02, length - 1.2), Vector3(wall_x + 0.14, y, zc), Kit.mat(Color(0.7, 0.85, 0.9, 0.5), 0.05))
		Kit.add_box(self, Vector3(0.02, 0.012, length - 1.2), Vector3(wall_x + 0.245, y - 0.015, zc), Kit.flat(Color(1.0, 0.75, 0.45) if s != 1 else Color(0.4, 0.8, 1.0)))
		var z := z0 + 0.7
		while z < z1 - 0.7:
			var h := rng.randf_range(0.85, 1.25)
			bottle_x.append(Transform3D(Basis.IDENTITY.scaled(Vector3(1, h, 1)), Vector3(wall_x + 0.14, y + 0.01 + 0.12 * h, z)))
			neck_x.append(Transform3D(Basis.IDENTITY, Vector3(wall_x + 0.14, y + 0.01 + 0.24 * h + 0.04, z)))
			bottle_c.append(palette[rng.randi() % palette.size()])
			z += rng.randf_range(0.11, 0.16)
	Kit.add_multimesh(self, Kit.cylinder_mesh(0.035, 0.24, -1.0, 12), bottle_x, Kit.mm_mat(0.12), bottle_c)
	Kit.add_multimesh(self, Kit.cylinder_mesh(0.012, 0.08, 0.016, 8), neck_x, Kit.mm_mat(0.12), bottle_c)
	var sign := _sign(Vector3(wall_x + 0.04, 3.3, zc), PI / 2, "THE  WORLDWIDE  BAR", 0.3, Color(1.0, 0.7, 0.3))
	sign.outline_size = 16
	sign.outline_modulate = Color(1.0, 0.4, 0.1, 0.35)
	# Chrome stools with red seats.
	var red := _fabric(Color("b3283a"))
	for i in 6:
		_stool(Vector3(front_x + 0.55, 0, z0 + 0.8 + i * 1.3), red)
	var warm := Kit.omni(self, Vector3(-12.6, 2.9, zc), Color(1.0, 0.78, 0.55), 1.1, 6.0)
	warm.light_cull_mask = Kit.VIS_INDOOR


func _gym() -> void:
	var court := Kit.tmat(Color("c9955c"), "planks", 0.6, 0.35)
	var wall := Kit.tmat(Color("dfe3e8"), "bricks", 0.6, 0.9)
	var ceiling := Kit.mat(Color("8e98a3"), 0.9)
	_room(7, 21, -7, 7, 7.0, court, wall, ceiling, Kit.mat(Color("2f5fa8"), 0.6), {"w": 0.0})
	var line := Kit.mat(Color(0.97, 0.97, 0.97), 0.6)
	var paint := Kit.mat(Color("2f5fa8"), 0.5)
	# The key: from the baseline at x = 20.8 out to the free-throw line at x = 16.2.
	Kit.add_box(self, Vector3(4.6, 0.006, 4.0), Vector3(18.5, 0.003, 0), paint)
	Kit.add_box(self, Vector3(0.06, 0.008, 4.0), Vector3(16.2, 0.004, 0), line)
	for z: float in [-2.0, 2.0]:
		Kit.add_box(self, Vector3(4.6, 0.008, 0.06), Vector3(18.5, 0.004, z), line)
	# The free-throw circle's outer half and the three-point line, dashed: curved dashes that
	# follow the arcs, evenly spaced, with a dash at each end. The three-point line runs
	# straight from where its arc ends to the baseline, 0.95 m in from each sideline.
	var dashes: Array = []
	_dashed_arc(dashes, Vector2(16.2, 0), 1.8, -PI / 2, PI / 2, 0.22, 0.14)
	var corner := 5.85
	var r3 := 6.4   # clear of the free-throw circle by 0.6 m
	var a_end := asin(corner / r3)
	_dashed_arc(dashes, Vector2(20.2, 0), r3, -a_end, a_end, 0.3, 0.15)
	for s: float in [-1.0, 1.0]:
		_dashed_line(dashes, Vector2(20.2 - cos(a_end) * r3, s * corner), Vector2(20.75, s * corner), 0.3, 0.15)
	var dm := MeshInstance3D.new()
	dm.mesh = _flat_strips(dashes, 0.06)
	dm.material_override = line
	dm.layers = Kit.vis_layers
	add_child(dm)
	Kit.add_box(self, Vector3(0.06, 0.008, 13.6), Vector3(9.5, 0.004, 0), line)
	# Bleachers along the north wall.
	var bench := _wood(Color("8a5a2e"), 0.6)
	for row in 3:   # row 0 is the front (lowest) step
		var z := -6.45 + (2 - row) * 0.7
		Kit.add_rbox(self, Vector3(9.0, 0.45 * (row + 1), 0.7), Vector3(14.0, 0.225 * (row + 1), z), Kit.mat(Color("5a5f66"), 0.6, 0.4), 0.02, Kit.LAYER_FURNITURE)
		Kit.add_rbox(self, Vector3(9.0, 0.05, 0.4), Vector3(14.0, 0.45 * (row + 1) + 0.025, z + 0.12), bench, 0.02)
	# Banners and high windows.
	var banners := [Color("c62f3a"), Color("2f5fa8"), Color("e9b23b"), Color("2f9d62")]
	for i in 4:
		Kit.add_box(self, Vector3(1.0, 1.6, 0.02), Vector3(10.5 + i * 2.6, 5.2, 6.75), Kit.tmat(banners[i], "fabric", 6.0, 0.9))
		Kit.add_cylinder(self, 0.015, 1.15, Vector3(10.5 + i * 2.6, 6.02, 6.74), Kit.mat(Color(0.3, 0.3, 0.3), 0.4, 0.8), 0, -1.0, 6, Vector3(0, 0, PI / 2))
	for i in 4:
		_window(Vector3(10.0 + i * 3.2, 5.6, -6.77), 0.0, Vector2(2.0, 1.2))
	_sign(Vector3(13.5, 4.2, 6.76), PI, "WORLDWIDE GYM", 0.4, Color(0.15, 0.2, 0.3))
	Kit.omni(self, Vector3(11.0, 6.2, 0), Color(1, 1, 1), 1.6, 11.0)
	Kit.omni(self, Vector3(18.0, 6.2, 0), Color(1, 1, 1), 1.8, 11.0)


func _lounge() -> void:
	var floor_m := Kit.tmat(Color("6a4630"), "planks", 0.5, 0.45)
	var wall := Kit.tmat(Color("7a5444"), "plaster", 0.5, 0.9)
	var ceiling := Kit.mat(Color("3a2a20"), 0.9)
	var panel := Kit.tmat(Color("4a2f1f"), "planks", 1.0, 0.5)
	_room(-21, -7, -7, 7, 4.0, floor_m, wall, ceiling, _wood(Color("2e1c12"), 0.4), {"e": 0.0, "n": SECRET_DOOR}, panel)
	# Fireplace on the west wall: a plaster chimney breast to the ceiling, a carved marble
	# surround (pilasters with capitals, a frieze and a moulded mantel shelf), a sooty brick
	# firebox, a marble hearth, iron andirons, a tool set and a rack of logs.
	var plaster := Kit.tmat(Color("8a6352"), "plaster", 0.5, 0.9)
	var marble := Kit.tmat(Color("e9e3d8"), "tiles", 0.12, 0.25)
	var marble_dk := Kit.tmat(Color("cfc6b6"), "tiles", 0.12, 0.3)
	var soot := Kit.tmat(Color(0.12, 0.1, 0.09), "bricks", 1.5, 0.95)
	var iron := Kit.mat(Color(0.08, 0.08, 0.09), 0.6, 0.5)
	var brass := Kit.mat(Color(0.75, 0.6, 0.3), 0.3, 0.85)
	var face_x := -20.25   # front face of the chimney breast
	Kit.add_box(self, Vector3(0.55, 4.0, 0.75), Vector3(face_x - 0.275, 2.0, -1.05), plaster, Kit.LAYER_FURNITURE)
	Kit.add_box(self, Vector3(0.55, 4.0, 0.75), Vector3(face_x - 0.275, 2.0, 1.05), plaster, Kit.LAYER_FURNITURE)
	Kit.add_box(self, Vector3(0.55, 3.0, 1.4), Vector3(face_x - 0.275, 2.5, 0), plaster, Kit.LAYER_FURNITURE)
	Kit.add_box(self, Vector3(0.05, 1.0, 1.4), Vector3(-20.775, 0.5, 0), soot)
	for sz: float in [-0.68, 0.68]:
		Kit.add_box(self, Vector3(0.53, 1.0, 0.04), Vector3(face_x - 0.275, 0.5, sz), soot)
	Kit.add_box(self, Vector3(0.6, 0.04, 1.4), Vector3(face_x - 0.27, 0.02, 0), Kit.mat(Color(0.08, 0.07, 0.06)), Kit.LAYER_FURNITURE)
	# Marble surround.
	for sz: float in [-1.0, 1.0]:
		var z := sz * 0.84
		Kit.add_box(self, Vector3(0.1, 0.12, 0.3), Vector3(face_x + 0.05, 0.06, z), marble_dk)
		Kit.add_box(self, Vector3(0.07, 1.0, 0.22), Vector3(face_x + 0.035, 0.6, z), marble)
		for k in 3:
			Kit.add_box(self, Vector3(0.012, 0.86, 0.025), Vector3(face_x + 0.072, 0.6, z - 0.06 + k * 0.06), marble_dk)
		Kit.add_rbox(self, Vector3(0.12, 0.16, 0.28), Vector3(face_x + 0.06, 1.18, z), marble_dk, 0.02)
		Kit.add_sphere(self, 0.05, Vector3(face_x + 0.1, 1.18, z), marble, 0, 10)
	Kit.add_box(self, Vector3(0.07, 0.26, 1.46), Vector3(face_x + 0.035, 1.13, 0), marble)
	Kit.add_rbox(self, Vector3(0.03, 0.12, 0.44), Vector3(face_x + 0.08, 1.13, 0), marble_dk, 0.02)
	Kit.add_box(self, Vector3(0.025, 0.02, 1.46), Vector3(face_x + 0.075, 1.0, 0), marble_dk)
	Kit.add_rbox(self, Vector3(0.26, 0.05, 2.1), Vector3(face_x + 0.1, 1.29, 0), marble_dk, 0.015)
	Kit.add_rbox(self, Vector3(0.34, 0.06, 2.24), Vector3(face_x + 0.12, 1.345, 0), marble, 0.02, Kit.LAYER_FURNITURE)
	# Hearth.
	Kit.add_rbox(self, Vector3(0.8, 0.06, 2.3), Vector3(face_x + 0.36, 0.03, 0), marble, 0.015, Kit.LAYER_FURNITURE)
	Kit.add_box(self, Vector3(0.6, 0.002, 1.4), Vector3(face_x + 0.32, 0.061, 0), marble_dk)
	# Andirons in front of the logs, and an iron grate.
	for sz: float in [-0.32, 0.32]:
		Kit.add_box(self, Vector3(0.5, 0.03, 0.03), Vector3(face_x - 0.28, 0.06, sz), iron)
		Kit.add_cylinder(self, 0.02, 0.3, Vector3(face_x - 0.04, 0.17, sz), iron, 0, 0.012, 8)
		Kit.add_sphere(self, 0.04, Vector3(face_x - 0.04, 0.35, sz), brass, 0, 12)
		Kit.add_cylinder(self, 0.03, 0.04, Vector3(face_x - 0.04, 0.02, sz), iron, 0, 0.04, 8)
	for k in 5:
		Kit.add_box(self, Vector3(0.03, 0.03, 0.6), Vector3(face_x - 0.45 + k * 0.08, 0.09, 0), iron)
	# Fire tools on a stand at the right (the log rack at the left is props.gd's).
	var tp := Vector3(face_x + 0.35, 0, 1.4)
	Kit.add_cylinder(self, 0.12, 0.02, tp + Vector3(0, 0.07, 0), iron, 0, -1.0, 16)
	Kit.add_cylinder(self, 0.012, 0.75, tp + Vector3(0, 0.45, 0), iron, 0, -1.0, 8)
	Kit.add_sphere(self, 0.03, tp + Vector3(0, 0.84, 0), brass, 0, 10)
	for k in 3:
		var a := TAU * k / 3.0
		var off := Vector3(cos(a) * 0.06, 0, sin(a) * 0.06)
		Kit.add_cylinder(self, 0.008, 0.66, tp + off + Vector3(0, 0.42, 0), iron, 0, -1.0, 6)
		Kit.add_sphere(self, 0.018, tp + off + Vector3(0, 0.76, 0), brass, 0, 8)
	Kit.add_box(self, Vector3(0.1, 0.12, 0.02), tp + Vector3(cos(0.0) * 0.06, 0.13, 0), iron)
	Kit.add_box(self, Vector3(0.08, 0.1, 0.05), tp + Vector3(cos(TAU / 3.0) * 0.06, 0.12, sin(TAU / 3.0) * 0.06), Kit.mat(Color(0.25, 0.2, 0.14), 0.9))
	var mantel := _wood(Color("3b2618"), 0.35)
	var top_y := 1.375
	for sz: float in [-0.95, 0.95]:
		Kit.add_cylinder(self, 0.045, 0.03, Vector3(face_x + 0.12, top_y + 0.015, sz), brass, 0, 0.035, 12)
		Kit.add_cylinder(self, 0.014, 0.2, Vector3(face_x + 0.12, top_y + 0.13, sz), brass, 0, 0.012, 8)
		Kit.add_cylinder(self, 0.022, 0.16, Vector3(face_x + 0.12, top_y + 0.31, sz), Kit.mat(Color(0.97, 0.95, 0.9)), 0, -1.0, 10)
		Kit.add_sphere(self, 0.011, Vector3(face_x + 0.12, top_y + 0.41, sz), Kit.mat(Color(1.0, 0.8, 0.4), 0.9, 0.0, 4.0), 0, 6)
	# Mantel clock, and a pair of little vases.
	Kit.add_rbox(self, Vector3(0.12, 0.24, 0.3), Vector3(face_x + 0.1, top_y + 0.12, 0), mantel, 0.04)
	Kit.add_cylinder(self, 0.09, 0.01, Vector3(face_x + 0.165, top_y + 0.14, 0), Kit.mat(Color(0.96, 0.94, 0.88)), 0, -1.0, 16, Vector3(0, 0, PI / 2))
	for sz: float in [-0.5, 0.5]:
		Kit.add_lathe(self, PackedVector2Array([Vector2(0, 0), Vector2(0.03, 0), Vector2(0.05, 0.05), Vector2(0.045, 0.11), Vector2(0.02, 0.15),
			Vector2(0.03, 0.18), Vector2(0, 0.18)]), Vector3(face_x + 0.1, top_y, sz), Kit.mat(Color(0.15, 0.3, 0.45), 0.2, 0.1), 14)
	var fire := Fire.new(0.95, 2.4, false)
	fire.bed_box = AABB(Vector3(-0.25, -0.1, -0.67), Vector3(0.57, 1.0, 1.34))   # the firebox, back wall to opening
	fire.position = Vector3(face_x - 0.3, 0.06, 0)
	add_child(fire)
	# Over the fireplace: in view from the Grand Hall through the doorway, so live there too.
	_painting(Vector3(-20.21, 2.35, 0), PI / 2, Vector2(1.3, 0.9), 13, false, ["Lounge", "Grand Hall"])
	_painting(Vector3(-18.6, 2.35, 6.77), PI, Vector2(1.5, 1.1), 9)
	_painting(Vector3(-7.23, 2.35, -4.0), -PI / 2, Vector2(1.3, 1.3), 7)
	_painting(Vector3(-7.23, 2.35, 4.0), -PI / 2, Vector2(1.6, 1.1), 4)
	# Seating round a rug facing the fire.
	Kit.add_rbox(self, Vector3(4.2, 0.014, 4.6), Vector3(-17.4, 0.007, 0), Kit.tmat(Color("2d4b3e"), "carpet", 3.0, 1.0), 0.006)
	Kit.add_box(self, Vector3(3.8, 0.016, 4.2), Vector3(-17.4, 0.008, 0), Kit.tmat(Color("3b6150"), "carpet", 3.0, 1.0))
	_sofa(Vector3(-15.6, 0, 0), -PI / 2, Color("8c2f39"), 2.6, Color("e0c27a"))
	_sofa(Vector3(-17.6, 0, -2.3), 0.0, Color("8c2f39"), 2.0, Color("e0c27a"))
	_sofa(Vector3(-17.6, 0, 2.3), PI, Color("8c2f39"), 2.0, Color("e0c27a"))
	_table(Vector3(-17.6, 0, 0), Vector3(1.2, 0.4, 1.4), mantel, mantel)
	# On the coffee table: a stack of books, a tray of candles, a vase of flowers.
	var ct := Vector3(-17.6, 0.4, 0)
	for k in 3:
		Kit.add_rbox(self, Vector3(0.26 - k * 0.03, 0.04, 0.19 - k * 0.02), ct + Vector3(0.2, 0.02 + k * 0.04, -0.35), _fabric([Color("7a2030"),
			Color("1e3d5c"), Color("c9a65a")][k]), 0.005, 0, Vector3(0, k * 0.25, 0))
	Kit.add_rbox(self, Vector3(0.36, 0.02, 0.2), ct + Vector3(-0.15, 0.01, 0.3), brass, 0.008)
	for k in 3:
		Kit.add_cylinder(self, 0.03, 0.08 + k * 0.04, ct + Vector3(-0.27 + k * 0.12, 0.06 + k * 0.02, 0.3), Kit.mat(Color(0.96, 0.93, 0.86)), 0, -1.0, 10)
		Kit.add_sphere(self, 0.008, ct + Vector3(-0.27 + k * 0.12, 0.11 + k * 0.04, 0.3), Kit.mat(Color(1.0, 0.8, 0.4), 0.9, 0.0, 4.0), 0, 6)
	Kit.add_lathe(self, PackedVector2Array([Vector2(0, 0), Vector2(0.05, 0), Vector2(0.07, 0.06), Vector2(0.055, 0.17), Vector2(0.03, 0.22),
		Vector2(0.04, 0.25), Vector2(0, 0.25)]), ct + Vector3(0.25, 0, 0.25), Kit.mat(Color(0.9, 0.88, 0.82), 0.15, 0.05), 16)
	var petals: Array[Transform3D] = []
	var petal_c: Array = []
	var frng := RandomNumberGenerator.new()
	frng.seed = 21
	for k in 9:
		var a := frng.randf() * TAU
		var head := ct + Vector3(0.25, 0, 0.25) + Vector3(cos(a) * 0.08, 0.36 + frng.randf() * 0.1, sin(a) * 0.08)
		Kit.add_cylinder(self, 0.004, head.y - ct.y - 0.2, (head + ct + Vector3(0.25, 0.2, 0.25)) / 2.0, Kit.mat(Color(0.25, 0.4, 0.15)), 0, -1.0, 4,
			Vector3(sin(a) * 0.2, 0, -cos(a) * 0.2))
		for j in 5:
			var pa := TAU * j / 5.0
			petals.append(Transform3D(Basis(Vector3.UP, pa) * Basis(Vector3.RIGHT, -0.6) * Basis.from_scale(Vector3(0.025, 0.006, 0.04)),
				head + Vector3(cos(pa) * 0.025, 0, sin(pa) * 0.025)))
			petal_c.append([Color(0.95, 0.85, 0.9), Color(0.85, 0.2, 0.3), Color(1.0, 0.75, 0.3)][k % 3])
	Kit.add_multimesh(self, Kit.sphere_mesh(1.0, 6), petals, Kit.mm_mat(0.6), petal_c)
	# A library globe by the bookshelves.
	var gp := Vector3(-12.9, 0, -5.7)
	Kit.add_lathe(self, PackedVector2Array([Vector2(0, 0), Vector2(0.2, 0), Vector2(0.2, 0.03), Vector2(0.05, 0.06), Vector2(0.035, 0.5),
		Vector2(0.06, 0.6), Vector2(0, 0.62)]), gp, mantel, 16)
	Kit.add_sphere(self, 0.25, gp + Vector3(0, 0.88, 0), Kit.tmat(Color(0.75, 0.68, 0.48), "plaster", 2.0, 0.5), 0, 24)
	var meridian := MeshInstance3D.new()
	var mtm := TorusMesh.new()
	mtm.inner_radius = 0.265
	mtm.outer_radius = 0.28
	mtm.rings = 40
	meridian.mesh = mtm
	meridian.material_override = brass
	meridian.position = gp + Vector3(0, 0.88, 0)
	meridian.rotation = Vector3(PI / 2, 0, 0.4)
	meridian.layers = Kit.vis_layers
	add_child(meridian)
	# Brass wall sconces with glowing shades either side of the east-wall paintings.
	for z: float in [-5.2, -2.8, 2.8, 5.2]:
		var sp := Vector3(-7.25, 2.4, z)
		Kit.add_box(self, Vector3(0.02, 0.18, 0.08), sp, brass)
		Kit.add_cylinder(self, 0.01, 0.16, sp + Vector3(-0.08, 0.02, 0), brass, 0, -1.0, 6, Vector3(0, 0, PI / 2))
		Kit.add_cylinder(self, 0.07, 0.12, sp + Vector3(-0.16, 0.12, 0), Kit.mat(Color(1.0, 0.86, 0.62), 0.9, 0.0, 1.8), 0, 0.045, 14)
	# Bookshelves along the north wall, full of books. The middle one is the secret room's door:
	# secret_room.gd builds it (anchor "secret_shelf"). Their shelves collide, so things put on
	# them stay (the secret book starts on one).
	var shelf := _wood(Color("3b2618"), 0.5)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var book_x: Array[Transform3D] = []
	var book_c: Array = []
	for i: int in [0, 2]:
		var p := _pivot(Vector3(SHELF_X[i], 0, SHELF_Z), 0.0)
		Kit.add_box(p, Vector3(2.0, 3.0, 0.04), Vector3(0, 1.5, -0.2), shelf, Kit.LAYER_FURNITURE)
		for sx: float in [-0.98, 0.98]:
			Kit.add_rbox(p, Vector3(0.05, 3.0, 0.42), Vector3(sx, 1.5, 0), shelf, 0.01, Kit.LAYER_FURNITURE)
		for row in 5:
			Kit.add_rbox(p, Vector3(1.92, 0.035, 0.4), Vector3(0, 0.1 + row * 0.68, 0), shelf, 0.008, Kit.LAYER_FURNITURE)
			if row < 4:
				row_books(p.transform, i, row, rng, book_x, book_c)
	Kit.add_multimesh(self, Kit.box_mesh(Vector3.ONE), book_x, Kit.mm_mat(0.8), book_c)
	# Card table with chairs, lamps, plants.
	var table_pos := Vector3(-11.5, 0, -4.0)
	_table(table_pos, Vector3(1.2, 0.75, 1.2), Kit.tmat(Color("1f5a3a"), "fabric", 6.0, 0.95), shelf)
	Kit.add_stand(self, Vector3(1.2, 0.04, 1.2), table_pos + Vector3(0, 0.75, 0))   # jump up and stand on it
	# Its chairs can be pulled out and moved (furniture.gd builds them).
	for a: float in [0.0, PI / 2, PI, -PI / 2]:
		var out := Vector3(sin(a), 0, cos(a))
		chairs.append([table_pos + out * 0.62, a + PI, shelf, _fabric(Color("6b2a30"))])
	_floor_lamp(Vector3(-14.0, 0, -2.6))
	_floor_lamp(Vector3(-14.0, 0, 2.6))
	_plant(Vector3(-20.3, 0, -6.2))
	_plant(Vector3(-20.3, 0, 6.2))
	_window(Vector3(-15.0, 2.0, 6.77), PI, Vector2(1.8, 1.6), Color(1.0, 0.75, 0.5))
	Kit.omni(self, Vector3(-11.0, 3.4, 0), Color(1.0, 0.85, 0.7), 1.0, 9.0)
	Kit.omni(self, Vector3(-11.0, 3.0, 5.0), Color(1.0, 0.8, 0.6), 0.7, 5.0)


# ---------------------------------------------------------------- outdoors

## The secret room: behind the lounge's middle bookshelf, north of the lounge and behind the
## games room's bar wall (secret_room.gd builds the bookshelf door and its book). The lounge's
## wall and this room's own both have the opening (SECRET_DOOR), and a wooden lining 1 cm proud
## of both hides their cut ends. Everything here is on its own visual layer, VIS_SECRET, lit only
## by its own lamp: no light shows through the walls either way. Its guest is secret_guest.gd
## (made by secret_room.gd); its library and wine cellar walls are secret_cellar.gd.
func _secret_room() -> void:
	Kit.vis_layers = Kit.VIS_SECRET
	# One continuous slab of white marble with gold veins (Kit.tex("marble"), seamless, a repeat
	# every SECRET_MARBLE m).
	var floor_m := Kit.tmat(Color.WHITE, "marble", 1.0 / SECRET_MARBLE, 0.15)
	var wall := Kit.tmat(Color("2f4a3c"), "plaster", 0.5, 0.9)
	var ceiling := Kit.mat(Color("2a2420"), 0.9)
	var panel := Kit.tmat(Color("3a2418"), "planks", 1.0, 0.5)
	var trim := _wood(Color("2e1c12"), 0.4)
	var brass := Kit.mat(Color(0.75, 0.6, 0.3), 0.3, 0.85)
	_room(-21, -14, -17, -7, 3.6, floor_m, wall, ceiling, trim, {"s": SECRET_DOOR, "n": Upstairs.ROOM_DOOR}, panel)
	# The opening through both walls (z -7.2 to -6.8): jambs and a head, from 1.2 cm proud of this
	# room's wall to 3 mm short of the lounge's face (the bookshelf's back covers that end).
	var d: Vector3 = SECRET_DOOR
	# Its floor runs on through the opening to the bookshelf: the lounge's floor stops at z -7, in
	# the middle of the walls, and from in here with the bookshelf shut the lounge isn't drawn
	# (room_cull), so the ground showed through there. A strip of this marble, 2 mm proud (no
	# face in the same plane as either floor), from this room's wall face (its edge a threshold
	# there) to the lounge's, between the jambs: its middle is just in this room (z < -7), so it
	# merges into this floor and is culled with it.
	var sill := Vector2(-7.215, -6.8)
	_s(Kit.add_box(self, Vector3(d.y, 0.01, sill.y - sill.x), Vector3(d.x, 0.002 - 0.005, (sill.x + sill.y) / 2.0), floor_m))
	var depth := 0.409
	var zc := -7.212 + depth / 2.0
	for sx: float in [-1.0, 1.0]:
		_s(Kit.add_box(self, Vector3(0.02, d.z + 0.01, depth), Vector3(d.x + sx * d.y / 2.0, (d.z + 0.01) / 2.0, zc), trim))
	_s(Kit.add_box(self, Vector3(d.y + 0.02, 0.02, depth), Vector3(d.x, d.z, zc), trim))
	# A casing round it on this side, as deep as the chair rail.
	for sx: float in [-1.0, 1.0]:
		_s(Kit.add_box(self, Vector3(0.1, d.z + 0.07, 0.075), Vector3(d.x + sx * (d.y / 2.0 + 0.04), (d.z + 0.07) / 2.0, -7.2375), trim))
	_s(Kit.add_box(self, Vector3(d.y + 0.2, 0.12, 0.075), Vector3(d.x, d.z + 0.07, -7.2375), trim))
	# A pendant lamp in the middle.
	var lamp := Vector3(-17.5, 3.6, -12.0)
	Kit.add_cylinder(self, 0.08, 0.03, lamp + Vector3(0, -0.015, 0), brass, 0, -1.0, 16)
	Kit.add_cylinder(self, 0.008, 0.5, lamp + Vector3(0, -0.28, 0), brass, 0, -1.0, 6)
	Kit.add_cylinder(self, 0.22, 0.24, lamp + Vector3(0, -0.64, 0), Kit.mat(Color(1.0, 0.85, 0.6), 0.9, 0.0, 1.5), 0, 0.09, 20)
	var light := Kit.omni(self, lamp + Vector3(0, -0.85, 0), Color(1.0, 0.82, 0.6), 1.3, 9.0)
	light.light_cull_mask = Kit.VIS_SECRET
	# A library on the west wall, a wine and whisky cellar on the east.
	cellar_detail = SecretCellar.build(self, _wood(Color("4a2c1b"), 0.5), brass)
	secret_bottle = cellar_detail[2]   # (the books, the bottles, the secret bottle)
	# A glass reception desk out from the cellar, the guest behind it.
	secret_desk = SecretDesk.build(self)
	cellar_detail.append(secret_desk)
	Kit.vis_layers = Kit.VIS_INDOOR


func _patio() -> void:
	var pavers := Kit.tmat(Color("cbbfab"), "pavers", 0.4, 0.85)
	# Floor round the pool hole: [x0, x1, z0, z1].
	var px0 := POOL.position.x
	var px1 := POOL.end.x
	var pz0 := POOL.position.y
	var pz1 := POOL.end.y
	for r: Array in [[-10.0, px0, 7.0, 21.0], [px1, 10.0, 7.0, 21.0], [px0, px1, 7.0, pz0], [px0, px1, pz1, 21.0]]:
		var west: bool = r[1] == px0
		_s(Kit.add_box(self, Vector3(r[1] - r[0], 0.1, r[3] - r[2]), Vector3((r[0] + r[1]) / 2.0, -0.05, (r[2] + r[3]) / 2.0), pavers, 0 if west else Kit.LAYER_STRUCTURE))
	# West of the pool the paving's edge is cut away at the ladder (ladder_notch), and the ground's
	# under it; props still land there (the furniture layer).
	var notch := ladder_notch()
	for r: Rect2 in Kit.cut_rects([Rect2(-10.0, 7.0, px0 + 10.0, 14.0)], notch):
		_collider(self, Vector3(r.size.x, 0.1, r.size.y), Vector3(r.get_center().x, -0.05, r.get_center().y), Kit.LAYER_STRUCTURE)
	_collider(self, Vector3(notch.size.x, 0.1, notch.size.y), Vector3(notch.get_center().x, -0.05, notch.get_center().y))
	_railing()
	# The house's back wall seen from outside: a Greek temple front (facade.gd) in front of the
	# old wall, which is now the dark stone at the back of its arches. The door frame sits in
	# the middle arch, with wall lights either side on the piers.
	var shell_from := get_child_count()
	Facade.materials()
	# Up to the balcony with the doorway; above it, the arch through to the upstairs hallway.
	_wall_x(7.06, -Facade.HALF, Facade.HALF, Facade.BALCONY_Y - 0.01, Facade.recess, 0.0, 0.08)
	Upstairs.arch_wall(self, -Facade.HALF, Facade.HALF, Facade.BALCONY_Y - 0.01, Facade.TOP, 7.02, 7.1, Facade.recess)
	Facade.build(self)
	for i in range(shell_from, get_child_count()):
		var n := get_child(i) as Node3D
		if n and not n in structure:
			_s(n)
	var trim := Kit.mat(Color(0.95, 0.94, 0.9), 0.5)
	for sx: float in [-1.0, 1.0]:
		# 1 cm into the opening and back to the hall's casing, so no wall ends show flush.
		Kit.add_rbox(self, Vector3(0.16, DOOR_H + 0.1, 0.2), Vector3(sx * (DOOR_W / 2.0 + 0.07), DOOR_H / 2.0, 7.1), trim, 0.02)
		var lamp := Vector3(sx * 2.0, 2.4, Facade.Z_FACE + 0.06)
		Kit.add_rbox(self, Vector3(0.14, 0.24, 0.1), lamp, Kit.mat(Color(0.08, 0.08, 0.08), 0.5, 0.5), 0.02)
		Kit.add_sphere(self, 0.05, lamp + Vector3(0, 0, 0.06), Kit.mat(Color(1.0, 0.82, 0.5), 0.5, 0.0, 4.0), 0, 10)
		Kit.add_sphere(self, 0.22, lamp + Vector3(0, 0, 0.06), Kit.halo_mat(Color(1.0, 0.7, 0.35), 0.5), 0, 12)
	Kit.add_rbox(self, Vector3(DOOR_W + 0.5, 0.18, 0.2), Vector3(0, DOOR_H + 0.08, 7.1), trim, 0.03)
	# Fire pit: a ring of rounded stones round a sunken bed, sofas round it.
	var fire_pos := Vector3(-5.0, 0, 15.0)
	var rock := Kit.tmat(Color("7a746c"), "plaster", 3.0, 0.95)
	var rng := RandomNumberGenerator.new()
	rng.seed = 21
	for i in 14:
		var a := TAU * i / 14.0
		var pos := fire_pos + Vector3(cos(a) * 0.82, 0.18, sin(a) * 0.82)
		Kit.add_rbox(self, Vector3(0.4, 0.36 + rng.randf_range(-0.04, 0.04), 0.26), pos, rock, 0.08, Kit.LAYER_FURNITURE,
			Vector3(rng.randf_range(-0.08, 0.08), -a + PI / 2, rng.randf_range(-0.06, 0.06)))
	Kit.add_cylinder(self, 0.7, 0.3, fire_pos + Vector3(0, 0.15, 0), Kit.tmat(Color(0.16, 0.15, 0.14), "plaster", 4.0, 1.0), Kit.LAYER_FURNITURE, -1.0, 20)
	var fire := Fire.new(0.9, 1.9)
	fire.bed_radius = 0.68   # logs inside the stones burn; any that roll out go out
	fire.position = fire_pos + Vector3(0, 0.3, 0)
	add_child(fire)
	for i in 3:
		var a := TAU * i / 3.0 + 0.5
		_sofa(fire_pos + Vector3(sin(a), 0, cos(a)) * 2.6, a + PI, Color("d9cbb5"), 2.0, Color("c0583a"))
	# Umbrella table and chairs in the corner by the house.
	var table_pos := Vector3(-7.3, 0, 9.7)
	var teak := _wood(Color("8a5a35"), 0.6)
	Kit.add_cylinder(self, 0.55, 0.04, table_pos + Vector3(0, 0.74, 0), teak, Kit.LAYER_FURNITURE, -1.0, 28)
	_stand_disc(table_pos, 0.55, 0.76)   # jump up and stand on it
	Kit.add_cylinder(self, 0.05, 0.72, table_pos + Vector3(0, 0.36, 0), teak, 0, 0.04, 10)
	Kit.add_cylinder(self, 0.3, 0.04, table_pos + Vector3(0, 0.02, 0), teak, 0, 0.25, 16)
	_umbrella(table_pos, Color("1f6f8b"))
	for k in 4:
		var a := TAU * k / 4.0 + PI / 4
		_chair(table_pos + Vector3(sin(a), 0, cos(a)) * 0.85, a + PI, teak, _fabric(Color("e8e2d4")))
	# Loungers along the pool, with an umbrella between two of them.
	for i in 3:
		_lounger(Vector3(0.75, 0, 12.4 + i * 2.25), PI / 2, i == 1)
	_umbrella(Vector3(0.9, 0, 13.55), Color("e8833a"))
	for p: Vector3 in [Vector3(-9.2, 0, 20.2), Vector3(9.2, 0, 20.2), Vector3(-9.2, 0, 7.9), Vector3(9.2, 0, 8.0), Vector3(9.2, 0, 14.0)]:
		_plant(p, 1.3)
	Kit.omni(self, Vector3(0, 3.0, 14.0), Color(1.0, 0.8, 0.55), 0.5, 10.0)


func _umbrella(pos: Vector3, color: Color) -> void:
	var pole := Kit.mat(Color(0.85, 0.85, 0.82), 0.4, 0.6)
	Kit.add_cylinder(self, 0.022, 2.4, pos + Vector3(0, 1.2, 0), pole, 0, -1.0, 8)
	var canopy := Kit.tmat(color, "fabric", 4.0, 0.9)
	Kit.add_cylinder(self, 1.3, 0.42, pos + Vector3(0, 2.25, 0), canopy, 0, 0.04, 8)
	Kit.add_cylinder(self, 1.3, 0.08, pos + Vector3(0, 2.0, 0), _fabric(color.lightened(0.5)), 0, 1.3, 8)
	Kit.add_sphere(self, 0.04, pos + Vector3(0, 2.5, 0), pole, 0, 8)
	var ribs: Array = []
	for i in 8:
		var a := TAU * (i + 0.5) / 8.0
		ribs.append(PackedVector3Array([pos + Vector3(0, 1.75, 0), pos + Vector3(cos(a) * 0.9, 2.08, sin(a) * 0.9)]))
	var rm := MeshInstance3D.new()
	rm.mesh = Kit.tube_mesh(ribs, 0.006, 4)
	rm.material_override = pole
	rm.layers = Kit.vis_layers
	add_child(rm)


## Sun lounger facing +z (feet end), backrest raised at -z.
func _lounger(pos: Vector3, yaw: float, towel := false) -> void:
	var p := _pivot(pos, yaw)
	var frame := Kit.mat(Color(0.93, 0.92, 0.88), 0.5)
	var pad := _fabric(Color("2fa6a0"))
	Kit.add_rbox(p, Vector3(0.68, 0.08, 1.9), Vector3(0, 0.3, 0), frame, 0.03)
	for sx: float in [-0.3, 0.3]:
		for sz: float in [-0.85, 0.85]:
			Kit.add_rbox(p, Vector3(0.05, 0.28, 0.05), Vector3(sx, 0.14, sz), frame, 0.015)
	Kit.add_rbox(p, Vector3(0.62, 0.08, 1.25), Vector3(0, 0.38, 0.3), pad, 0.035)
	Kit.add_rbox(p, Vector3(0.62, 0.08, 0.7), Vector3(0, 0.55, -0.6), pad, 0.035, 0, Vector3(0.65, 0, 0))
	Kit.add_rbox(p, Vector3(0.64, 0.05, 0.7), Vector3(0, 0.5, -0.64), frame, 0.02, 0, Vector3(0.65, 0, 0))
	if towel:
		Kit.add_rbox(p, Vector3(0.5, 0.015, 0.8), Vector3(0, 0.43, 0.35), _fabric(Color("f2c14e")), 0.006)
		for i in 3:
			Kit.add_box(p, Vector3(0.49, 0.017, 0.06), Vector3(0, 0.434, 0.05 + i * 0.25), Kit.mat(Color("e05a47"), 0.9))
	_collider(p, Vector3(0.7, 0.45, 1.9), Vector3(0, 0.22, 0))
	# Jump up and stand on it: the flat pad, and up the raised backrest.
	Kit.add_stand(p, Vector3(0.68, 0.04, 1.3), Vector3(0, 0.42, 0.3))
	Kit.add_stand(p, Vector3(0.62, 0.04, 0.7), Vector3(0, 0.55, -0.6) + Basis(Vector3.RIGHT, 0.65) * Vector3(0, 0.04, 0), Vector3(0.65, 0, 0))


## The patio railing: glass panels between slim posts, with a handrail on top, round three
## sides, and a wide gap at the back leading down to the lawn. Invisible walls stop you.
func _railing() -> void:
	var white := Kit.mat(Color("f3eee6"), 0.55)
	# One faint, glossy glass material for every panel: a single merged transparent mesh,
	# and only a thin sheet of overdraw when you look through it.
	var glass := Kit.mat(Color(0.78, 0.92, 0.95, 0.16), 0.05)
	var segs: Array = [   # [from, to] at floor level
		# From the corner columns' pedestals.
		[Vector3(-10, 0, 8.45), Vector3(-10, 0, 21)],
		[Vector3(10, 0, 8.45), Vector3(10, 0, 21)],
		[Vector3(-10, 0, 21), Vector3(-PATIO_GAP, 0, 21)],
		[Vector3(PATIO_GAP, 0, 21), Vector3(10, 0, 21)],
	]
	for s: Array in segs:
		var a: Vector3 = s[0]
		var b: Vector3 = s[1]
		var length := a.distance_to(b)
		var mid := (a + b) / 2.0
		var along_x := absf(b.x - a.x) > absf(b.z - a.z)
		var size := Vector3(length, 0.05, 0.1) if along_x else Vector3(0.1, 0.05, length)
		_s(Kit.add_rbox(self, size, mid + Vector3(0, 1.045, 0), white, 0.02))
		_s(Kit.add_box(self, size * Vector3(1, 1.2, 0.6) if along_x else size * Vector3(0.6, 1.2, 1), mid + Vector3(0, 0.07, 0), white))
		var pane := Vector3(length, 0.92, 0.012) if along_x else Vector3(0.012, 0.92, length)
		_s(Kit.add_box(self, pane, mid + Vector3(0, 0.555, 0), glass))
		var posts := int(ceil(length / 2.4))
		for i in posts + 1:
			var pp := a.lerp(b, float(i) / posts)
			_s(Kit.add_rbox(self, Vector3(0.09, 1.06, 0.09), pp + Vector3(0, 0.53, 0), white, 0.015))
		var wall := StaticBody3D.new()
		wall.collision_layer = Kit.LAYER_STRUCTURE
		wall.collision_mask = 0
		var cs := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = Vector3(length, 1.1, 0.15) if along_x else Vector3(0.15, 1.1, length)
		cs.shape = shape
		wall.position = mid + Vector3(0, 0.55, 0)
		wall.add_child(cs)
		add_child(wall)
	# Steps down to the lawn through the gap.
	for i in 2:
		_s(Kit.add_rbox(self, Vector3(PATIO_GAP * 2.0, 0.05, 0.4), Vector3(0, -0.03 - i * 0.02, 21.25 + i * 0.4), Kit.tmat(Color("cbbfab"), "pavers", 0.4, 0.85), 0.01))


func _pool() -> void:
	var c := Vector3(POOL.get_center().x, 0, POOL.get_center().y)
	var w := POOL.size.x
	var l := POOL.size.y
	var depth := -POOL_FLOOR
	var tile := Kit.tmat(Color(0.62, 0.86, 0.95), "tiles", 1.0, 0.3)
	var band := Kit.tmat(Color(0.12, 0.35, 0.6), "tiles", 4.0, 0.3)
	# Basin: the shallow floor, a steep slope down to the deep end under the diving tower, its
	# floor, and the walls (as deep as the deep end, but for the shallow end's), a band of dark
	# tiles at the waterline.
	var z0 := POOL.position.y
	var z1 := POOL.end.y
	_s(Kit.add_box(self, Vector3(w, 0.1, DEEP_Z.x - z0), Vector3(c.x, POOL_FLOOR - 0.05, (z0 + DEEP_Z.x) / 2.0), tile, Kit.LAYER_STRUCTURE))
	_s(Kit.add_box(self, Vector3(w, 0.1, z1 - DEEP_Z.y), Vector3(c.x, DEEP_FLOOR - 0.05, (DEEP_Z.y + z1) / 2.0), tile, Kit.LAYER_STRUCTURE))
	var drop := Vector2(DEEP_Z.y - DEEP_Z.x, POOL_FLOOR - DEEP_FLOOR)
	var tilt := atan2(drop.y, drop.x)   # about x: its +z end goes down
	var mid := Vector3(c.x, (POOL_FLOOR + DEEP_FLOOR) / 2.0, (DEEP_Z.x + DEEP_Z.y) / 2.0) - Basis(Vector3.RIGHT, tilt) * Vector3(0, 0.05, 0)
	_s(Kit.add_box(self, Vector3(w, 0.1, drop.length()), mid, tile, Kit.LAYER_STRUCTURE, Vector3(tilt, 0, 0)))
	var deep := -DEEP_FLOOR
	for side: Array in [[Vector3(w + 0.2, depth, 0.1), Vector3(0, -depth / 2.0, -l / 2.0 - 0.05)], [Vector3(w + 0.2, deep, 0.1), Vector3(0, -deep / 2.0, l / 2.0 + 0.05)],
			[Vector3(0.1, deep, l), Vector3(-w / 2.0 - 0.05, -deep / 2.0, 0)], [Vector3(0.1, deep, l), Vector3(w / 2.0 + 0.05, -deep / 2.0, 0)]]:
		var west: bool = side[1].x < 0.0
		_s(Kit.add_box(self, side[0], c + side[1], tile, 0 if west else Kit.LAYER_STRUCTURE))
	# The west wall stops you but for a gap at the ladder, where its ramp takes you up and out.
	var gap := Vector2(LADDER_Z - LADDER_HALF - 0.1, LADDER_Z + LADDER_HALF + 0.1)
	for zr: Vector2 in [Vector2(POOL.position.y, gap.x), Vector2(gap.y, POOL.end.y)]:
		_collider(self, Vector3(0.1, deep, zr.y - zr.x), Vector3(POOL.position.x - 0.05, -deep / 2.0, (zr.x + zr.y) / 2.0), Kit.LAYER_STRUCTURE)
	for side: Array in [[Vector3(w, 0.15, 0.01), Vector3(0, -0.1, -l / 2.0 + 0.005)], [Vector3(w, 0.15, 0.01), Vector3(0, -0.1, l / 2.0 - 0.005)],
			[Vector3(0.01, 0.15, l), Vector3(-w / 2.0 + 0.005, -0.1, 0)], [Vector3(0.01, 0.15, l), Vector3(w / 2.0 - 0.005, -0.1, 0)]]:
		_s(Kit.add_box(self, side[0], c + side[1], band))
	# Lane line and lights in the walls.
	var lane := Kit.tmat(Color(0.1, 0.3, 0.55), "tiles", 4.0, 0.3)
	_s(Kit.add_box(self, Vector3(0.2, 0.01, DEEP_Z.x - z0 - 0.5), Vector3(c.x, POOL_FLOOR + 0.006, (z0 + 0.5 + DEEP_Z.x) / 2.0), lane))
	_s(Kit.add_box(self, Vector3(0.2, 0.01, z1 - DEEP_Z.y - 0.5), Vector3(c.x, DEEP_FLOOR + 0.006, (DEEP_Z.y + z1 - 0.5) / 2.0), lane))
	for sz: float in [-1.0, 1.0]:
		var lp := c + Vector3(w / 2.0 - 0.005, -0.6, sz * 2.0)
		_s(Kit.add_cylinder(self, 0.1, 0.02, lp, Kit.mat(Color(0.7, 0.95, 1.0), 0.3, 0.0, 3.0), 0, -1.0, 16, Vector3(0, 0, PI / 2)))
	var under := Kit.omni(self, c + Vector3(0, -1.2, 1.0), Color(0.5, 0.9, 1.0), 1.2, 5.0)
	under.omni_attenuation = 2.0
	pool_nodes.append(under)
	# Water.
	var water := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(w, l)
	plane.subdivide_width = 12
	plane.subdivide_depth = 16
	water.mesh = plane
	var sh := Shader.new()
	sh.code = WATER_SHADER
	var wm := ShaderMaterial.new()
	wm.shader = sh
	water.material_override = wm
	water.position = c + Vector3(0, WATER_Y, 0)
	water.layers = Kit.vis_layers
	add_child(water)
	_s(water)
	pool_nodes.append(water)
	# Coping round the edge (balls and props land on it).
	var coping := Kit.tmat(Color("eee8de"), "pavers", 1.5, 0.7)
	for side: Array in [[Vector3(w + 0.7, 0.07, 0.35), Vector3(0, 0.035, -l / 2.0 - 0.175)], [Vector3(w + 0.7, 0.07, 0.35), Vector3(0, 0.035, l / 2.0 + 0.175)],
			[Vector3(0.35, 0.07, l), Vector3(-w / 2.0 - 0.175, 0.035, 0)], [Vector3(0.35, 0.07, l), Vector3(w / 2.0 + 0.175, 0.035, 0)]]:
		Kit.add_rbox(self, side[0], c + side[1], coping, 0.03, Kit.LAYER_FURNITURE)
	# You can't walk into the pool (but you can jump in, and walk in down the ladder: main.gd).
	pool_blocker = _collider(self, Vector3(w + 2.0 * POOL_EDGE, 2.0, l + 2.0 * POOL_EDGE), c + Vector3(0, 1.0, 0), Kit.LAYER_BLOCKER)
	# Ladder on the west side: two bent rails and three treads. Each rail is one smooth tube (like
	# the hot tub's handrails): up from a flange on the coping, over in an arch, down into the water.
	var steel := Kit.mat(Color(0.97, 0.97, 0.98), 0.2, 0.95)   # polished steel, near white so it doesn't read dark
	var lx := POOL.position.x
	for sz: float in [-0.25, 0.25]:
		var z := 13.0 + sz
		var rail := PackedVector3Array([Vector3(lx - 0.3, 0.0, z), Vector3(lx - 0.3, 0.95, z), Vector3(lx + 0.14, 0.95, z),
			Vector3(lx + 0.14, -1.0, z)])
		var lm := MeshInstance3D.new()
		lm.mesh = Kit.smooth_tube_mesh(rail, 0.022, 0.19, 12)
		lm.material_override = steel
		lm.layers = Kit.vis_layers
		add_child(lm)
		Kit.add_cylinder(self, 0.045, 0.012, Vector3(lx - 0.3, 0.078, z), steel, 0, -1.0, 16)
	for i in 3:
		Kit.add_rbox(self, Vector3(0.12, 0.03, 0.5), Vector3(lx + 0.12, -0.3 - i * 0.3, 13.0), steel, 0.01)
	# Floats bobbing on the water.
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.28
	torus.outer_radius = 0.5
	torus.rings = 24
	torus.ring_segments = 12
	ring.mesh = torus
	ring.material_override = Kit.mat(Color(1.0, 0.45, 0.55), 0.35)
	ring.position = c + Vector3(1.2, WATER_Y, -1.5)
	ring.layers = Kit.vis_layers
	add_child(ring)
	_floats.append(ring)
	# A beach ball: white with coloured bands.
	var ball := Node3D.new()
	ball.position = c + Vector3(-1.4, WATER_Y, 1.8)
	add_child(ball)
	Kit.add_sphere(ball, 0.2, Vector3(0, 0.12, 0), Kit.mat(Color(0.97, 0.97, 0.95), 0.3), 0, 16)
	var bands := [Color(0.95, 0.2, 0.2), Color(0.2, 0.45, 0.95), Color(1, 0.8, 0.15)]
	for i in 3:
		var band_mesh := TorusMesh.new()
		band_mesh.inner_radius = 0.17
		band_mesh.outer_radius = 0.205
		band_mesh.rings = 24
		band_mesh.ring_segments = 6
		var bm := MeshInstance3D.new()
		bm.mesh = band_mesh
		bm.material_override = Kit.mat(bands[i], 0.3)
		bm.position = Vector3(0, 0.12, 0)
		bm.rotation = Vector3(PI / 2, i * PI / 3, 0)
		bm.layers = Kit.vis_layers
		ball.add_child(bm)
	_floats.append(ball)
	pool_nodes.append_array(_floats)


## Strings of warm bulbs on real wires: round the patio's edges between posts, and across it
## from hooks on the house. Each bulb hangs on a short drop from the wire in a socket and has
## a glow round it. Bulbs, sockets and glows are MultiMeshes.
func _string_lights() -> void:
	var wood := _wood(Color("4a3020"), 0.7)
	var h := 3.3
	var posts := [Vector3(-9.35, 0, 8.75), Vector3(-9.6, 0, 20.6), Vector3(-3.3, 0, 20.6), Vector3(3.3, 0, 20.6),
		Vector3(9.6, 0, 20.6), Vector3(9.35, 0, 8.75)]
	for p: Vector3 in posts:
		Kit.add_cylinder(self, 0.07, h + 0.15, p + Vector3(0, (h + 0.15) / 2.0, 0), wood, Kit.LAYER_FURNITURE, 0.055, 10)
		Kit.add_sphere(self, 0.07, p + Vector3(0, h + 0.17, 0), wood, 0, 8)
		Kit.add_cylinder(self, 0.2, 0.06, p + Vector3(0, 0.03, 0), Kit.mat(Color(0.3, 0.3, 0.3), 0.6, 0.4), 0, 0.12, 12)
	# Hooks on the front of the four middle columns.
	var hooks := [Vector3(-6.65, 3.6, 8.3), Vector3(-3.1, 3.6, 8.3), Vector3(3.1, 3.6, 8.3), Vector3(6.65, 3.6, 8.3)]
	for hk: Vector3 in hooks:
		Kit.add_cylinder(self, 0.015, 0.12, hk, Kit.mat(Color(0.1, 0.1, 0.1)), 0, -1.0, 6, Vector3(PI / 2, 0, 0))
	var top := Vector3(0, h, 0)
	var spans: Array = []   # [a, b, sag]
	for i in posts.size() - 1:
		var a: Vector3 = posts[i] + top
		var b: Vector3 = posts[i + 1] + top
		spans.append([a, b, 0.25 + a.distance_to(b) * 0.035])
	spans.append([hooks[0], posts[3] + top, 0.8])
	spans.append([hooks[3], posts[2] + top, 0.8])
	spans.append([hooks[1], posts[1] + top, 0.75])
	spans.append([hooks[2], posts[4] + top, 0.75])
	var wires: Array = []
	var bulbs: Array[Transform3D] = []
	var sockets: Array[Transform3D] = []
	var halos: Array[Transform3D] = []
	var tint: Array = []
	for s: Array in spans:
		var a: Vector3 = s[0]
		var b: Vector3 = s[1]
		var length := a.distance_to(b)
		var pts := Kit.catenary(a, b, s[2], maxi(int(length * 2.0), 8))
		wires.append(pts)
		var count := int(length / 0.9)
		for k in count:
			var t := (k + 0.5) / count
			var on := a.lerp(b, t)
			on.y -= s[2] * 4.0 * t * (1.0 - t)
			var drop := on - Vector3(0, 0.07, 0)
			wires.append(PackedVector3Array([on, drop]))
			sockets.append(Transform3D(Basis.IDENTITY, drop - Vector3(0, 0.02, 0)))
			var bulb := drop - Vector3(0, 0.075, 0)
			bulbs.append(Transform3D(Basis.IDENTITY.scaled(Vector3(1.0, 1.35, 1.0)), bulb))
			halos.append(Transform3D(Basis.IDENTITY, bulb))
			tint.append(Color(1.0, 0.86, 0.6).lerp(Color(1.0, 0.72, 0.42), randf()))
	var wm := MeshInstance3D.new()
	wm.mesh = Kit.tube_mesh(wires, 0.005, 4)
	wm.material_override = Kit.mat(Color(0.06, 0.06, 0.06), 0.6)
	wm.layers = Kit.vis_layers
	add_child(wm)
	string_lights.append(Kit.add_multimesh(self, Kit.cylinder_mesh(0.017, 0.045, 0.014, 8), sockets, Kit.mat(Color(0.08, 0.08, 0.08), 0.5)))
	var bulb_mat := StandardMaterial3D.new()
	bulb_mat.vertex_color_use_as_albedo = true
	bulb_mat.emission_enabled = true
	bulb_mat.emission = Color(1.0, 0.75, 0.45)
	bulb_mat.emission_energy_multiplier = 3.5
	bulb_mat.roughness = 0.3
	string_lights.append(Kit.add_multimesh(self, Kit.sphere_mesh(0.032, 10), bulbs, bulb_mat, tint))
	string_lights.append(Kit.add_multimesh(self, Kit.sphere_mesh(0.2, 12), halos, Kit.halo_mat(Color(1.0, 0.68, 0.32), 0.55)))
	# A couple of soft lights so the bulbs actually light the patio.
	string_lights.append(Kit.omni(self, Vector3(-5.0, 2.8, 11.0), Color(1.0, 0.75, 0.45), 0.6, 8.0))
	string_lights.append(Kit.omni(self, Vector3(5.0, 2.8, 17.0), Color(1.0, 0.75, 0.45), 0.6, 8.0))


func _grounds() -> void:
	# The ground, in pieces round the pool and the hot tub's deck (the tub is sunk into it) so
	# you can see down into them.
	var grass := Kit.tmat(Color("4f7d3b"), "grass", 0.3, 1.0)
	# The tub's deck rect (its local x, z) turned into world space.
	var tub: Array = anchors["hot_tub"]
	var deck: Rect2 = HotTub.DECK
	var tb := Basis(Vector3.UP, tub[1])
	var a: Vector3 = tub[0] + tb * Vector3(deck.position.x, 0, deck.position.y)
	var b: Vector3 = tub[0] + tb * Vector3(deck.end.x, 0, deck.end.y)
	var deck_world := Rect2(minf(a.x, b.x), minf(a.z, b.z), absf(b.x - a.x), absf(b.z - a.z))
	var pieces: Array = [Rect2(-80, -50, 160, 160)]
	for hole: Rect2 in [POOL, deck_world]:
		pieces = Kit.cut_rects(pieces, hole)
	var notch := ladder_notch()
	for r: Rect2 in pieces:
		var mid := r.get_center()
		var cut := r.intersects(notch)
		_s(Kit.add_box(self, Vector3(r.size.x, 0.1, r.size.y), Vector3(mid.x, -0.1, mid.y), grass, 0 if cut else Kit.LAYER_STRUCTURE))
		if cut:   # the piece under the pool's ladder: its collider has the paving's notch too
			for c: Rect2 in Kit.cut_rects([r], notch):
				_collider(self, Vector3(c.size.x, 0.1, c.size.y), Vector3(c.get_center().x, -0.1, c.get_center().y), Kit.LAYER_STRUCTURE)
	# Trees: trunks and leafy crowns of several overlapping balls, all MultiMeshes.
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var trunks: Array[Transform3D] = []
	var crowns: Array[Transform3D] = []
	var crown_c: Array = []
	var placed := 0
	while placed < 26:
		var p := Vector3(rng.randf_range(-45, 45), -0.05, rng.randf_range(10, 70))
		if absf(p.x) < 15.0 and p.z < 38.0:
			continue
		var s := rng.randf_range(0.8, 1.6)
		trunks.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s, s)), p + Vector3(0, 1.5 * s, 0)))
		for k in 6:
			var off := Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-0.4, 0.8), rng.randf_range(-1.0, 1.0)) * s
			var r := rng.randf_range(1.0, 1.6) * s
			crowns.append(Transform3D(Basis.IDENTITY.scaled(Vector3(r, r * 0.85, r)), p + Vector3(0, 3.6 * s, 0) + off))
			crown_c.append(Color(0.17, 0.36, 0.16).lerp(Color(0.3, 0.5, 0.22), rng.randf()))
		placed += 1
	_s(Kit.add_multimesh(self, Kit.cylinder_mesh(0.22, 3.0, 0.14, 8), trunks, Kit.tmat(Color("5a3d26"), "bark", 1.0, 1.0)))
	_s(Kit.add_multimesh(self, Kit.sphere_mesh(1.0, 10), crowns, Kit.mm_mat(0.95, "grass", 0.6), crown_c))
	# Hedges round the lawn, with flowers along the front, and a gap at the patio steps.
	var hedge := Kit.tmat(Color("2f5a2c"), "grass", 1.5, 1.0)
	var hedges := [[Vector3(-13, 0.6, 29.5), Vector3(0.9, 1.2, 17)], [Vector3(13, 0.6, 29.5), Vector3(0.9, 1.2, 17)],
		[Vector3(0, 0.6, 38.2), Vector3(26.9, 1.2, 0.9)], [Vector3(-11.4, 0.6, 14.5), Vector3(0.9, 1.1, 14.5)],
		[Vector3(11.4, 0.6, 14.5), Vector3(0.9, 1.1, 14.5)]]
	var flowers: Array[Transform3D] = []
	var flower_c: Array = []
	var palette := [Color(0.95, 0.3, 0.4), Color(1.0, 0.85, 0.3), Color(0.85, 0.5, 0.95), Color(1, 1, 1), Color(1.0, 0.55, 0.2)]
	for hd: Array in hedges:
		var pos: Vector3 = hd[0]
		var size: Vector3 = hd[1]
		_s(Kit.add_rbox(self, size, pos, hedge, 0.3))
		var long := maxf(size.x, size.z)
		for i in int(long * 3.0):
			var t := rng.randf_range(-0.5, 0.5) * long
			var side := 1.0 if rng.randf() > 0.5 else -1.0
			var fp := pos + (Vector3(t, 0, side * (size.z / 2.0 + 0.15)) if size.x > size.z else Vector3(side * (size.x / 2.0 + 0.15), 0, t))
			fp.y = rng.randf_range(0.05, 0.25)
			flowers.append(Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * rng.randf_range(0.7, 1.3)), fp))
			flower_c.append(palette[rng.randi() % palette.size()])
	_s(Kit.add_multimesh(self, Kit.sphere_mesh(0.06, 6), flowers, Kit.mm_mat(0.8), flower_c))
	# Stepping stones from the steps to the cornhole boards.
	var stones: Array[Transform3D] = []
	for i in 9:
		stones.append(Transform3D(Basis(Vector3.UP, rng.randf_range(-0.4, 0.4)), Vector3(-1.4 + 0.25 * sin(i * 1.7), -0.045, 22.4 + i * 1.0)))
	_s(Kit.add_multimesh(self, Kit.rbox_mesh(Vector3(0.6, 0.04, 0.45), 0.08), stones, Kit.tmat(Color("b3aa9c"), "plaster", 2.0, 0.9)))
	Kit.omni(self, Vector3(0, 3.0, 28.0), Color(1.0, 0.8, 0.55), 0.5, 9.0)
