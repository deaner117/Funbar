extends Node3D
## Things to pick up, throw and play with, plus the fixtures they live on:
##   cake (hall coffee table)        throw it hard and it splats; a fresh one appears
##   drinks (cooler on the patio)    bring one to your mouth: cheers
##   beers (on the hot tub's lip)    the same
##   meat (BBQ grill)                on the grill it cooks: raw, browned, then charred
##   logs (racks by the fire pit and   rounds and split wood of every size (firewood.gd). Put
##     the lounge fireplace)           one on a fire and it catches, feeds the fire, chars
##                                     black and, after ten minutes, burns away; one that
##                                     falls out or is taken out goes out. Racks restock
##                                     from a hidden pool, so a fire can grow as big as you like
##   marshmallows on sticks          hold in the fire to toast; too long and it catches fire
##                                   (shake it out); bring it to your mouth to eat it
##   cornhole bags (lawn)            through the hole scores
##
## Like the basketballs, each prop is simulated by whoever last grabbed it (the host for ones
## nobody has touched) and streamed to everyone else. That owner also decides events (burnt,
## splat, caught fire, eaten, scored) and sends them. Cooking is worked out by everyone from
## where things are, and synced whenever the prop moves.

const Kit := preload("res://src/core/kit.gd")
const Fire := preload("res://src/hangout/fire.gd")
const Button3D := preload("res://src/ui/button3d.gd")
const Firewood := preload("res://src/hangout/firewood.gd")

const SEND_HZ := 20.0
const THROW_BOOST := 1.05
const STICK_L := 0.9
## Logs: seconds to catch once in a fire and to go out once out of it; seconds of burning to
## char black, to start burning out and to be gone (ash) after that.
const CATCH_S := 5.0
const OUT_S := 3.0
const CHAR_S := 300.0
const BURN_S := 600.0
const ASH_S := 60.0
## A log in the hidden pool is "gone" this long; the rack restocks from it.
const RESERVE := 1.0e9
const LOGS_PER_SLOT := 4
const RAW := {"patty": Color(0.74, 0.34, 0.34), "sausage": Color(0.86, 0.56, 0.5), "steak": Color(0.66, 0.2, 0.22)}
const COOKED := Color(0.42, 0.24, 0.12)
const CHARRED := Color(0.09, 0.06, 0.05)
const CAN_COLORS := [Color(0.75, 0.08, 0.1), Color(0.15, 0.6, 0.25), Color(0.12, 0.35, 0.8), Color(0.95, 0.55, 0.1),
	Color(0.9, 0.85, 0.2), Color(0.55, 0.2, 0.6)]


class Prop extends RigidBody3D:
	var game: Node
	var index := 0
	var kind := ""
	var home := Transform3D.IDENTITY
	var owner_slot := 0
	var hand: Node = null
	var hold := Transform3D.IDENTITY
	var remote_held := false
	var target := Transform3D.IDENTITY
	var target_v := Vector3.ZERO
	var send_in := 0.0
	var moving_for := 0.0
	var reach := 0.08
	var touched := false
	var cook := 0.0
	var shown_cook := -1.0
	var cook_mat: StandardMaterial3D
	var marks: Node3D
	var on_fire := false
	var flame: GPUParticles3D
	var hot_for := 0.0
	var gone_until := 0.0
	var half_len := 0.0   # logs: half the length, for grabbing anywhere along it
	var burn := 0.0       # logs: 0 cold .. 1 well alight (cook is seconds spent burning)
	var fire: Node = null # logs: the fire it's in
	var vis: MeshInstance3D
	var shown_burn := Vector3(-1, -1, -1)
	var slot := -1        # logs: which rack slot it restocks
	var vol := 1.0        # logs: size, in standard logs (how much it feeds a fire)
	var last_speed := 0.0
	var scored := true
	var cheers_at := 0.0
	var half_size := Vector3.ZERO   # grabbed anywhere in this box round its origin (the book)
	## Settings > Range grab may fly it to a hand from afar (not the secret book: its glow would
	## give it away).
	var range_grab := true

	func grab_distance(p: Vector3) -> float:
		if gone_until > 0.0:
			return INF
		if kind == "marsh" or kind == "log":
			var half := STICK_L / 2.0 if kind == "marsh" else half_len
			var c := Geometry3D.get_closest_point_to_segment(p, to_global(Vector3(0, 0, -half)), to_global(Vector3(0, 0, half)))
			return c.distance_to(p) - (0.04 if kind == "marsh" else reach)
		if kind == "keg":
			# Anywhere on the keg (its origin is at the bottom): the distance outside its cylinder,
			# coupler included; a hand inside it is nearest of all.
			var l := to_local(p)
			var out := Vector2(maxf(Vector2(l.x, l.z).length() - 0.205, 0.0), maxf(maxf(-l.y, l.y - 0.655), 0.0))
			return out.length() - 0.05
		if half_size != Vector3.ZERO:
			var out := (to_local(p).abs() - half_size).max(Vector3.ZERO)
			return out.length() - 0.04
		return global_position.distance_to(p) - reach

	func on_grab(h: Node) -> bool:
		return game.grab(self, h)

	func on_release(h: Node) -> void:
		game.let_go(self, h)

	func on_trigger(h: Node) -> void:
		game.prop_trigger(self, h)

	## Where a marshmallow is, on the end of its stick.
	func tip() -> Vector3:
		return to_global(Vector3(0, 0, -STICK_L / 2.0 + 0.03))


class Grill extends Node3D:
	## The BBQ's cooking surface as a heat source: hot just above the grate.
	var half := Vector2(0.36, 0.2)

	func _ready() -> void:
		add_to_group("heat")

	func heat_at(p: Vector3) -> float:
		var l := to_local(p)
		if absf(l.x) > half.x or absf(l.z) > half.y or l.y < -0.03 or l.y > 0.16:
			return 0.0
		return 1.0


var main: Node
var props: Array[Prop] = []

## kind -> Callable(prop, hand): what the trigger does while holding one (the arcade blaster).
var trigger_handlers := {}
## kind -> Callable(prop): adds the visuals of a kind another module owns (the secret book).
var builders := {}
## kind -> Callable(prop, event, from slot): events of a kind another module handles.
var event_handlers := {}
var _boards: Array[Node3D] = []
## The two cornhole boards' pivots (lawn_games.gd puts them away while another game is on).
var _corn: Array[Node3D] = []
var _corn_on := true
var _sizzle: AudioStreamPlayer3D
var _grill: Grill
var _shapes := {}
var _slots := 0          # log rack slots so far (_build_woodpile)
var _restock_in := 0.0
var _empty_for := {}     # slot -> seconds it has had no log on it
var _slot_home := {}     # slot -> where its log sits on the rack
var _fuel := {}          # fire -> fuel on it this frame (_burn_log)
var _flame_pts := {}     # fire -> Array of world points along its burning logs
var _crumb_pm: ParticleProcessMaterial   # the cake's splat: made once (_crumb_parts)
var _crumb_mesh: QuadMesh


## anchors: the mansion's anchor dictionary (cake, bbq, cooler, woodpile, marsh_stand,
## cornhole_a, cornhole_b, pool).
func setup(anchors: Dictionary) -> void:
	_crumb_parts()
	# One crumb at your feet a moment after the start, so the splat's shaders are compiled then
	# and not mid-throw.
	get_tree().create_timer(1.5).timeout.connect(func() -> void:
		var cam: Node3D = main.camera if main else null
		if cam and cam.is_inside_tree():
			_make_crumbs(cam.global_position - cam.global_basis.z * 0.5 + Vector3(0, -1.3, 0), 1))
	var specs: Array = []   # [kind, home Transform3D, extra]
	var cake: Array = anchors["cake"]
	specs.append(["cake", Transform3D(Basis(Vector3.UP, cake[1]), cake[0]), null])
	# The fixtures are all outdoors, lit by the sun.
	var layers_before := Kit.vis_layers
	Kit.vis_layers = Kit.VIS_OUTDOOR
	specs += _build_bbq(_pivot(anchors["bbq"]))
	specs += _build_cooler(_pivot(anchors["cooler"]))
	specs += _build_woodpile(_pivot(anchors["woodpile"]), 1.7, false, 0.5)
	specs += _build_marsh_stand(_pivot(anchors["marsh_stand"]))
	_corn = [_pivot(anchors["cornhole_a"]), _pivot(anchors["cornhole_b"])]
	specs += _build_cornhole(_corn[0], Color(0.78, 0.12, 0.12))
	specs += _build_cornhole(_corn[1], Color(0.12, 0.3, 0.75))
	Kit.vis_layers = Kit.VIS_INDOOR
	specs += _build_woodpile(_pivot(anchors["woodpile_lounge"]), 0.78, true, 0.0)
	Kit.vis_layers = layers_before
	# Merge the fixtures' meshes (before the props exist, so those stay separate); the lounge's
	# log rack apart from the rest, which are outdoors.
	Kit.merge_static(self, _corn, func(p: Vector3) -> String: return "lounge" if p.x < -14.0 and p.z < 7.0 else "out")
	for c in _corn:   # each board merged on its own, so it can be put away
		Kit.merge_static(c, [], func(_p: Vector3) -> String: return "")
	for s: Array in specs:
		_make(s[0], s[1], s[2])
	# Only one log per rack slot is out to begin with; the rest wait in the pool.
	for b in props:
		if b.kind == "log" and b.slot >= 0 and b != _slot_logs(b.slot)[0]:
			_hide(b, RESERVE)
	_sizzle = AudioStreamPlayer3D.new()
	_sizzle.stream = Fire.crackle_stream()
	_sizzle.pitch_scale = 2.6
	_sizzle.unit_size = 1.5
	_sizzle.max_distance = 12.0
	_sizzle.volume_db = -60.0
	_grill.add_child(_sizzle)
	_apply_ownership()


func _pivot(a: Array) -> Node3D:
	var n := Node3D.new()
	n.position = a[0]
	n.rotation.y = a[1]
	add_child(n)
	return n


# ---------------------------------------------------------------- fixtures

func _build_bbq(p: Node3D) -> Array:
	var body := Kit.mat(Color(0.1, 0.1, 0.11), 0.45, 0.5)
	var steel := Kit.mat(Color(0.72, 0.72, 0.74), 0.3, 0.9)
	var black := Kit.mat(Color(0.04, 0.04, 0.04), 0.6)
	# Cart with doors, wheels and side shelves.
	Kit.add_rbox(p, Vector3(0.9, 0.6, 0.5), Vector3(0, 0.45, 0), body, 0.03, Kit.LAYER_FURNITURE)
	for sx: float in [-0.2, 0.2]:
		Kit.add_rbox(p, Vector3(0.38, 0.5, 0.02), Vector3(sx, 0.45, 0.255), Kit.mat(Color(0.16, 0.16, 0.17), 0.4, 0.5), 0.008)
		Kit.add_cylinder(p, 0.008, 0.22, Vector3(sx * 0.35, 0.5, 0.28), steel, 0, -1.0, 8)
	for sx: float in [-0.38, 0.38]:
		for sz: float in [-0.18, 0.18]:
			Kit.add_cylinder(p, 0.06, 0.04, Vector3(sx, 0.06, sz), black, 0, -1.0, 14, Vector3(0, 0, PI / 2))
	for sx: float in [-0.62, 0.62]:
		Kit.add_rbox(p, Vector3(0.32, 0.03, 0.46), Vector3(sx, 0.9, 0), steel, 0.01, Kit.LAYER_FURNITURE)
	# Firebox, glowing burners, grate (collides, so food sits on it).
	Kit.add_rbox(p, Vector3(0.84, 0.18, 0.48), Vector3(0, 0.84, 0), steel, 0.02)
	Kit.add_box(p, Vector3(0.74, 0.01, 0.4), Vector3(0, 0.915, 0), Kit.mat(Color(0.05, 0.04, 0.04)))
	for i in 3:
		Kit.add_box(p, Vector3(0.66, 0.012, 0.03), Vector3(0, 0.922, -0.12 + i * 0.12), Kit.mat(Color(1.0, 0.32, 0.06), 0.9, 0.0, 3.0))
	var bars: Array = []
	for i in 11:
		var z := -0.19 + i * 0.038
		bars.append(PackedVector3Array([Vector3(-0.37, 0.94, z), Vector3(0.37, 0.94, z)]))
	var grate := MeshInstance3D.new()
	grate.mesh = Kit.tube_mesh(bars, 0.005, 4)
	grate.material_override = Kit.mat(Color(0.18, 0.18, 0.18), 0.5, 0.7)
	grate.layers = Kit.vis_layers
	p.add_child(grate)
	var gb := StaticBody3D.new()
	gb.collision_layer = Kit.LAYER_FURNITURE
	gb.collision_mask = 0
	var gcs := CollisionShape3D.new()
	var gshape := BoxShape3D.new()
	gshape.size = Vector3(0.76, 0.02, 0.42)
	gcs.shape = gshape
	gcs.position = Vector3(0, 0.935, 0)
	gb.add_child(gcs)
	p.add_child(gb)
	# Open lid behind, with a handle; control knobs on the front.
	Kit.add_rbox(p, Vector3(0.84, 0.46, 0.05), Vector3(0, 1.17, -0.27), steel, 0.02, 0, Vector3(-0.2, 0, 0))
	var handle := MeshInstance3D.new()
	handle.mesh = Kit.tube_mesh([PackedVector3Array([Vector3(-0.25, 1.38, -0.28), Vector3(-0.25, 1.40, -0.36),
		Vector3(0.25, 1.40, -0.36), Vector3(0.25, 1.38, -0.28)])], 0.009, 6)
	handle.material_override = steel
	handle.layers = Kit.vis_layers
	p.add_child(handle)
	for i in 3:
		Kit.add_cylinder(p, 0.025, 0.03, Vector3(-0.22 + i * 0.22, 0.82, 0.255), black, 0, -1.0, 12, Vector3(PI / 2, 0, 0))
	_grill = Grill.new()
	_grill.position = Vector3(0, 0.945, 0)
	p.add_child(_grill)
	# A platter of meat on the right shelf, and a couple of patties already on.
	Kit.add_cylinder(p, 0.15, 0.012, Vector3(0.62, 0.921, 0), Kit.mat(Color(0.95, 0.95, 0.93), 0.3), 0, -1.0, 20)
	var specs: Array = []
	var shelf := Vector3(0.62, 0.94, 0)
	specs.append(["patty", p.transform * Transform3D(Basis.IDENTITY, shelf + Vector3(-0.05, 0, -0.06)), null])
	specs.append(["patty", p.transform * Transform3D(Basis.IDENTITY, shelf + Vector3(0.06, 0, -0.05)), null])
	specs.append(["sausage", p.transform * Transform3D(Basis(Vector3.UP, 0.2), shelf + Vector3(0, 0.005, 0.05)), null])
	specs.append(["sausage", p.transform * Transform3D(Basis(Vector3.UP, 0.1), shelf + Vector3(0.0, 0.005, 0.1)), null])
	specs.append(["steak", p.transform * Transform3D(Basis(Vector3.UP, -0.3), Vector3(-0.62, 0.94, 0.0)), null])
	specs.append(["patty", p.transform * Transform3D(Basis.IDENTITY, Vector3(-0.14, 0.965, -0.02)), null])
	specs.append(["patty", p.transform * Transform3D(Basis.IDENTITY, Vector3(0.1, 0.965, 0.04)), null])
	specs.append(["sausage", p.transform * Transform3D(Basis(Vector3.UP, 1.5), Vector3(0.28, 0.965, -0.05)), null])
	Kit.add_label(p, "BBQ - grab the meat, put it on the grill", 0.035, Vector3(0, 0.7, 0.27), 0.0, Color(1, 0.9, 0.7))
	return specs


func _build_cooler(p: Node3D) -> Array:
	var shell := Kit.mat(Color(0.16, 0.42, 0.72), 0.5)
	var white := Kit.mat(Color(0.95, 0.95, 0.93), 0.5)
	var w := 0.62
	var d := 0.4
	var h := 0.4
	Kit.add_rbox(p, Vector3(w, 0.04, d), Vector3(0, 0.04, 0), shell, 0.015, Kit.LAYER_FURNITURE)
	for sz: float in [-1.0, 1.0]:
		Kit.add_rbox(p, Vector3(w, h, 0.04), Vector3(0, h / 2.0 + 0.02, sz * (d / 2.0 - 0.02)), shell, 0.015, Kit.LAYER_FURNITURE)
	for sx: float in [-1.0, 1.0]:
		Kit.add_rbox(p, Vector3(0.04, h, d), Vector3(sx * (w / 2.0 - 0.02), h / 2.0 + 0.02, 0), shell, 0.015, Kit.LAYER_FURNITURE)
		Kit.add_rbox(p, Vector3(0.04, 0.03, 0.16), Vector3(sx * (w / 2.0 + 0.01), h - 0.04, 0), white, 0.01)
	# Open lid leaning back, and ice.
	Kit.add_rbox(p, Vector3(w + 0.02, 0.05, d), Vector3(0, h + 0.17, -d / 2.0 - 0.04), white, 0.02, 0, Vector3(-1.35, 0, 0))
	Kit.add_box(p, Vector3(w - 0.08, 0.2, d - 0.08), Vector3(0, 0.16, 0), Kit.tmat(Color(0.85, 0.93, 0.98), "plaster", 6.0, 0.15), Kit.LAYER_FURNITURE)
	var specs: Array = []
	for i in 6:
		var x := -0.18 + (i % 3) * 0.18
		var z := -0.08 + (i / 3) * 0.16
		specs.append(["can", p.transform * Transform3D(Basis.IDENTITY, Vector3(x, 0.325, z)), CAN_COLORS[i]])
	var b := Button3D.new("Tidy up", Vector2(0.2, 0.065), Color(0.3, 0.45, 0.35), _on_tidy)
	b.position = Vector3(0, 0.32, d / 2.0 + 0.005)
	p.add_child(b)
	Kit.add_label(p, "DRINKS", 0.05, Vector3(0, 0.22, d / 2.0 + 0.005), 0.0, Color(1, 1, 1))
	return specs


## A log rack: two rails with a post at each end, and `slots` places along it where a log lies
## across the rails. Each slot has LOGS_PER_SLOT logs of its own (all different, firewood.gd):
## one on the rack, the rest in the pool until it's taken. iron: the lounge's black iron one.
## A log rack `length` long. With `stack_h`, a stacked pile of split wood fills it that high
## (one mesh, just to look at) and the logs to take lie on top; otherwise they lie on the rails.
## The top logs are in slots sized to the widest of each slot's pool logs.
func _build_woodpile(p: Node3D, length: float, iron: bool, stack_h: float) -> Array:
	var m := Kit.mat(Color(0.07, 0.07, 0.075), 0.5, 0.6) if iron else Kit.tmat(Color(0.36, 0.24, 0.15), "grain", 2.0, 0.8)
	var rail_top := 0.15
	var top := rail_top
	if stack_h > 0.0:
		top = _build_stack(p, length - 0.1, rail_top, stack_h)
	var post_h := 0.45 if iron else top + 0.4
	for sz: float in [-0.12, 0.12]:
		Kit.add_rbox(p, Vector3(length, 0.06, 0.06 if iron else 0.08), Vector3(0, 0.12, sz), m, 0.01, Kit.LAYER_FURNITURE)
		for sx: float in [-length / 2.0, length / 2.0]:
			Kit.add_rbox(p, Vector3(0.05, post_h, 0.05), Vector3(sx, post_h / 2.0, sz), m, 0.01, Kit.LAYER_FURNITURE)
	if not iron:
		for sx: float in [-length / 2.0, length / 2.0]:
			Kit.add_rbox(p, Vector3(0.05, 0.05, 0.3), Vector3(sx, post_h - 0.03, 0), m, 0.01, Kit.LAYER_FURNITURE)
	var specs: Array = []
	var x := -length / 2.0 + 0.04
	while true:
		var slot_specs: Array = []
		var w := 0.0
		for n in LOGS_PER_SLOT:
			var s := Firewood.spec(1000 + _slots * 10 + n)
			slot_specs.append(s)
			w = maxf(w, Firewood.bounds(s).size.x)
		w += 0.025
		if x + w > length / 2.0 - 0.04:
			break
		var at := Vector3(x + w / 2.0, top + 0.004, 0)
		_slot_home[_slots] = p.transform * at
		for s: Dictionary in slot_specs:
			s["slot"] = _slots
			var rest := Firewood.rest(s)
			specs.append(["log", p.transform * Transform3D(rest.basis, at + rest.origin), s])
		_slots += 1
		x += w
	if not iron:
		Kit.add_label(p, "FIREWOOD - put logs on the fire", 0.035, Vector3(0, post_h + 0.1, 0), 0.0, Color(1, 0.9, 0.7))
	return specs


## Rows of split wood stacked between the rack's ends from `y0` up about `height`: one mesh with
## the logs' own material and a box to rest the top logs on. Returns the height of the top.
func _build_stack(p: Node3D, length: float, y0: float, height: float) -> float:
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var seed := 5000
	var base := y0
	var top := y0
	while base < y0 + height - 0.06:
		var x := -length / 2.0
		var row_h := 0.0
		var row_n := 0
		while true:
			var s := Firewood.spec(seed)
			seed += 1
			var box := Firewood.bounds(s)
			if x + box.size.x > length / 2.0:
				break
			var rest := Firewood.rest(s)
			var at := Vector3(x - box.position.x, base - rng.randf_range(0.0, 0.015), rng.randf_range(-0.03, 0.03))
			st.append_from(Firewood.mesh(s), 0, Transform3D(Basis(Vector3.UP, rng.randf_range(-0.05, 0.05)), at) * rest)
			x += box.size.x + rng.randf_range(0.0, 0.012)
			row_h += box.size.y
			row_n += 1
			top = maxf(top, at.y + box.size.y)
		# The next row settles into this one's gaps.
		base += row_h / maxi(row_n, 1) * 0.82
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = Firewood.material()
	mi.layers = Kit.vis_layers
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.add_child(mi)
	var body := StaticBody3D.new()
	body.collision_layer = Kit.LAYER_FURNITURE
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var bx := BoxShape3D.new()
	bx.size = Vector3(length, top - y0, 0.3)
	cs.shape = bx
	cs.position = Vector3(0, (top + y0) / 2.0, 0)
	body.add_child(cs)
	p.add_child(body)
	return top


func _build_marsh_stand(p: Node3D) -> Array:
	var wood := Kit.tmat(Color(0.45, 0.3, 0.18), "grain", 2.0, 0.7)
	Kit.add_rbox(p, Vector3(0.5, 0.03, 0.36), Vector3(0, 0.6, 0), wood, 0.01, Kit.LAYER_FURNITURE)
	for sx: float in [-0.21, 0.21]:
		for sz: float in [-0.14, 0.14]:
			Kit.add_cylinder(p, 0.018, 0.59, Vector3(sx, 0.295, sz), wood, 0, 0.014, 8)
	# A bag of marshmallows.
	Kit.add_rbox(p, Vector3(0.14, 0.18, 0.07), Vector3(0.15, 0.705, -0.08), Kit.mat(Color(0.95, 0.96, 1.0), 0.4), 0.025)
	Kit.add_label(p, "MARSHMALLOWS", 0.016, Vector3(0.15, 0.72, -0.044), 0.0, Color(0.2, 0.35, 0.8))
	var specs: Array = []
	for i in 3:
		specs.append(["marsh", p.transform * Transform3D(Basis.IDENTITY, Vector3(-0.15 + i * 0.1, 0.636, 0.05)), null])
	Kit.add_label(p, "Roast a marshmallow: hold it near the flames,\nthen bring it to your mouth", 0.025, Vector3(0, 0.75, 0.19), 0.0, Color(1, 0.95, 0.8))
	return specs


func _build_cornhole(p: Node3D, bag_color: Color) -> Array:
	var wood := Kit.tmat(Color(0.82, 0.68, 0.48), "grain", 1.5, 0.7)
	var board := Node3D.new()
	board.position = Vector3(0, 0.19, 0)
	board.rotation.x = atan2(0.22, 1.2)
	p.add_child(board)
	Kit.add_rbox(board, Vector3(0.6, 0.025, 1.2), Vector3.ZERO, wood, 0.008)
	Kit.add_stand(board, Vector3(0.6, 0.02, 1.2), Vector3(0, 0.0125, 0))   # jump up and stand on it (it slopes)
	Kit.add_box(board, Vector3(0.5, 0.002, 0.1), Vector3(0, 0.0135, 0.35), Kit.mat(bag_color, 0.8))
	Kit.add_cylinder(board, 0.085, 0.003, Vector3(0, 0.0128, -0.37), Kit.mat(Color(0.02, 0.02, 0.02)), 0, -1.0, 24)
	for sx: float in [-0.29, 0.29]:
		Kit.add_rbox(board, Vector3(0.03, 0.08, 1.2), Vector3(sx, -0.04, 0), wood, 0.008)
	Kit.add_rbox(p, Vector3(0.04, 0.3, 0.04), Vector3(-0.25, 0.15, -0.55), wood, 0.008)
	Kit.add_rbox(p, Vector3(0.04, 0.3, 0.04), Vector3(0.25, 0.15, -0.55), wood, 0.008)
	# The board's surface collides as four pieces round a square hole, so bags can drop in.
	var body := StaticBody3D.new()
	body.collision_layer = Kit.LAYER_FURNITURE
	body.collision_mask = 0
	board.add_child(body)
	var hole := 0.09
	for piece: Array in [
		[Vector3(0.6, 0.025, 0.6 - (-0.37 + hole)), Vector3(0, 0, (0.6 + (-0.37 + hole)) / 2.0)],
		[Vector3(0.6, 0.025, (-0.37 - hole) + 0.6), Vector3(0, 0, (-0.6 + (-0.37 - hole)) / 2.0)],
		[Vector3(0.3 - hole, 0.025, hole * 2.0), Vector3(-(0.3 + hole) / 2.0, 0, -0.37)],
		[Vector3(0.3 - hole, 0.025, hole * 2.0), Vector3((0.3 + hole) / 2.0, 0, -0.37)],
	]:
		var cs := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = piece[0]
		cs.shape = sh
		cs.position = piece[1]
		body.add_child(cs)
	_boards.append(board)
	var specs: Array = []
	for i in 4:
		specs.append(["bag", p.transform * Transform3D(Basis(Vector3.UP, i * 0.4), Vector3(0.5, 0.02 + i * 0.036, 0.75)), bag_color])
	return specs


## Shows the cornhole boards and bags, or puts them away (on this headset; every headset does
## the same from lawn_games.gd's choice of game). Put away, the boards' colliders and stands are
## out of the world and the bags are hidden; shown again, the bags are back on their piles.
func set_cornhole(on: bool) -> void:
	_corn_on = on
	for c in _corn:
		c.visible = on
		c.process_mode = Node.PROCESS_MODE_INHERIT if on else Node.PROCESS_MODE_DISABLED
	for b in props_of("bag"):
		if on and b.gone_until > 0.0:
			_restore(b)
		elif not on:
			_hide(b, RESERVE)


## Puts a prop back where it started, owned by this headset, for everyone.
func return_home(b: Prop) -> void:
	if b.hand != null or b.gone_until > 0.0:
		return
	b.owner_slot = main.me()
	b.remote_held = false
	_restore(b)
	_send(b)


## The cornhole boards (their surface is the local y = 0.0125 plane, the hole at z = -0.37).
func cornhole_boards() -> Array[Node3D]:
	return _boards


# ---------------------------------------------------------------- the props themselves

## Adds a prop for another module (arcade balls, the blaster, cocktails). Call in the same
## order on every headset: props are matched up by index.
func add_prop(kind: String, home: Transform3D, extra: Variant = null) -> Prop:
	_make(kind, home, extra)
	var b := props[props.size() - 1]
	b.owner_slot = main.host_slot()
	b.freeze = b.owner_slot != main.me()
	return b


func props_of(kind: String) -> Array[Prop]:
	var out: Array[Prop] = []
	for b in props:
		if b.kind == kind:
			out.append(b)
	return out


## Hides a prop on every headset (the bartender is holding it).
func take_for_serving(b: Prop) -> void:
	if b.hand != null:
		return
	_event(b, "serve")


## Puts a prop down at xf for everyone (the bartender serving a drink).
func place(b: Prop, xf: Transform3D) -> void:
	if b.hand != null:
		return
	b.owner_slot = main.me()
	b.remote_held = false
	b.gone_until = 0.0
	b.global_transform = xf
	b.target = xf
	b.target_v = Vector3.ZERO
	b.linear_velocity = Vector3.ZERO
	b.angular_velocity = Vector3.ZERO
	b.moving_for = 0.0
	_send(b)
	_event(b, "show")


func prop_trigger(b: Prop, hand: Node) -> void:
	if trigger_handlers.has(b.kind):
		(trigger_handlers[b.kind] as Callable).call(b, hand)


## Puts a prop back home now (and tells everyone), e.g. a skee-ball returning down the chute.
func send_home(b: Prop) -> void:
	if b.hand != null:
		return
	b.owner_slot = main.me()
	b.remote_held = false
	_restore(b)
	b.freeze = false
	_send(b)


func _make(kind: String, home: Transform3D, extra: Variant) -> void:
	var b := Prop.new()
	b.game = self
	b.index = props.size()
	b.kind = kind
	b.range_grab = kind != "book"
	b.home = home
	b.collision_layer = Kit.LAYER_BALL
	b.collision_mask = Kit.LAYER_STRUCTURE | Kit.LAYER_FURNITURE | Kit.LAYER_BALL
	b.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	b.continuous_cd = true
	b.angular_damp = 0.5
	var pm := PhysicsMaterial.new()
	pm.friction = 0.9
	pm.bounce = 0.05
	b.physics_material_override = pm
	var shape: Shape3D
	var shape_rot := Vector3.ZERO
	var shape_pos := Vector3.ZERO
	match kind:
		"cake":
			b.mass = 1.2
			b.reach = 0.14
			shape = _cyl_shape(0.16, 0.15)
			shape_pos = Vector3(0, 0.075, 0)
			_cake_visual(b)
			b.contact_monitor = true
			b.max_contacts_reported = 2
			b.body_entered.connect(_on_cake_hit.bind(b))
		"can":
			b.mass = 0.35
			b.reach = 0.05
			pm.bounce = 0.2
			shape = _cyl_shape(0.033, 0.122)
			_can_visual(b, extra)
		"patty", "sausage", "steak":
			b.mass = 0.2
			b.reach = 0.07
			if kind == "patty":
				shape = _cyl_shape(0.055, 0.022)
			elif kind == "sausage":
				var cap := CapsuleShape3D.new()
				cap.radius = 0.018
				cap.height = 0.16
				shape = cap
				shape_rot = Vector3(0, 0, PI / 2)
			else:
				var bx := BoxShape3D.new()
				bx.size = Vector3(0.15, 0.022, 0.1)
				shape = bx
			_meat_visual(b)
		"log":
			# A rough, heavy-ish piece of wood that stays where it's put: high friction, no
			# bounce, and damping so rounds don't roll off a fire (more while burning).
			var s: Dictionary = extra
			b.slot = int(s["slot"])
			b.half_len = float(s["length"]) / 2.0
			b.vol = float(s["vol"])
			b.mass = clampf(1.4 * b.vol, 0.5, 4.0)
			b.reach = maxf(0.04, Firewood.radius(s) * 0.8)   # a big split piece: grab it at its surface
			pm.friction = 1.0
			pm.rough = true
			pm.bounce = 0.0
			b.angular_damp = 2.5
			b.linear_damp = 0.1
			shape = Firewood.shape(s)
			b.vis = _vis(b, Firewood.mesh(s), Firewood.material())
			b.vis.set_instance_shader_parameter("seed", float(s["seed"]))
		"marsh":
			b.mass = 0.25
			var cap := CapsuleShape3D.new()
			cap.radius = 0.02
			cap.height = STICK_L
			shape = cap
			shape_rot = Vector3(PI / 2, 0, 0)
			_marsh_visual(b)
		"bag":
			b.mass = 0.45
			b.reach = 0.08
			pm.friction = 1.0
			pm.bounce = 0.0
			b.angular_damp = 3.0
			b.linear_damp = 0.2
			var bx := BoxShape3D.new()
			bx.size = Vector3(0.15, 0.035, 0.15)
			shape = bx
			_bag_visual(b, extra)
		"skee":
			b.mass = 0.25
			b.reach = 0.07
			pm.friction = 0.6
			pm.bounce = 0.25
			b.angular_damp = 0.05
			var sp := SphereShape3D.new()
			sp.radius = 0.045
			shape = sp
			_vis(b, Kit.sphere_mesh(0.045, 16), Kit.tmat(Color(0.62, 0.38, 0.2), "grain", 12.0, 0.35, 0.0, false))
		"minibb":
			b.mass = 0.3
			b.reach = 0.1
			pm.friction = 0.8
			pm.bounce = 0.7
			b.angular_damp = 0.2
			var sp := SphereShape3D.new()
			sp.radius = 0.09
			shape = sp
			_vis(b, Kit.sphere_mesh(0.09, 18), Kit.mat(Color(0.93, 0.45, 0.13), 0.7))
			for r in 2:
				var ring := MeshInstance3D.new()
				var tm := TorusMesh.new()
				tm.inner_radius = 0.0885
				tm.outer_radius = 0.0925
				tm.rings = 24
				tm.ring_segments = 4
				ring.mesh = tm
				ring.material_override = Kit.mat(Color(0.1, 0.08, 0.06), 0.8)
				ring.rotation = Vector3(PI / 2, 0, 0) if r == 0 else Vector3(0, 0, PI / 2)
				b.add_child(ring)
		"blaster":
			b.mass = 0.8
			b.reach = 0.12
			var bx := BoxShape3D.new()
			bx.size = Vector3(0.05, 0.12, 0.45)
			shape = bx
			shape_pos = Vector3(0, 0.02, -0.12)
			_blaster_visual(b)
		"cocktail":
			b.mass = 0.3
			b.reach = 0.06
			shape = _cyl_shape(0.035, 0.16)
			shape_pos = Vector3(0, 0.08, 0)
			_cocktail_visual(b, extra)
		"beer":
			b.mass = 0.5
			b.reach = 0.07
			shape = _cyl_shape(0.041, 0.155)
			shape_pos = Vector3(0, 0.0775, 0)
			_beer_visual(b)
		"box":
			# An empty cardboard box: light, and it slides rather than rolls.
			var size: Vector3 = extra
			b.mass = 0.8 + 3.0 * size.x * size.y * size.z
			b.reach = maxf(size.x, maxf(size.y, size.z)) * 0.5
			pm.friction = 0.8
			pm.bounce = 0.05
			b.angular_damp = 1.0
			var bx := BoxShape3D.new()
			bx.size = size
			shape = bx
			b.vis = _vis(b, _box_mesh(size, b.index), _box_mat())
		"keg":
			# A full keg: heavy enough to shove boxes and cans aside, not to roll about.
			b.mass = 15.0
			b.reach = 0.22
			pm.friction = 0.7
			pm.bounce = 0.0
			b.angular_damp = 1.5
			b.linear_damp = 0.1
			shape = _cyl_shape(0.203, 0.585)
			shape_pos = Vector3(0, 0.2925, 0)
			var keg := _keg()
			b.vis = _vis(b, keg[0], keg[1])
		"book":
			# The secret room's book (secret_room.gd draws it and handles opening it): extra is
			# its size, origin in the middle.
			var size: Vector3 = extra
			b.mass = 0.8
			b.angular_damp = 1.0
			pm.friction = 0.8
			pm.bounce = 0.02
			b.half_size = size / 2.0
			var bx := BoxShape3D.new()
			bx.size = size
			shape = bx
	if builders.has(kind):
		(builders[kind] as Callable).call(b)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.rotation = shape_rot
	cs.position = shape_pos
	b.add_child(cs)
	b.add_to_group("grabbable")
	add_child(b)
	b.global_transform = home
	b.target = home
	props.append(b)


func _cyl_shape(r: float, h: float) -> CylinderShape3D:
	var s := CylinderShape3D.new()
	s.radius = r
	s.height = h
	return s


func _vis(parent: Node3D, mesh: Mesh, m: Material, pos := Vector3.ZERO, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = m
	mi.position = pos
	mi.rotation = rot
	mi.layers = Kit.VIS_ALL
	parent.add_child(mi)
	return mi


## A chunky toy blaster: grip at the origin, barrel pointing along -z.
func _blaster_visual(b: Prop) -> void:
	var body := Kit.mat(Color(0.95, 0.45, 0.1), 0.4)
	var dark := Kit.mat(Color(0.12, 0.12, 0.14), 0.5, 0.3)
	var chrome := Kit.mat(Color(0.8, 0.82, 0.86), 0.2, 0.7)
	_vis(b, Kit.rbox_mesh(Vector3(0.04, 0.11, 0.05), 0.015), dark, Vector3(0, -0.035, 0.01), Vector3(0.25, 0, 0))
	_vis(b, Kit.rbox_mesh(Vector3(0.055, 0.07, 0.24), 0.02), body, Vector3(0, 0.04, -0.06))
	_vis(b, Kit.cylinder_mesh(0.016, 0.26, -1.0, 12), chrome, Vector3(0, 0.05, -0.3), Vector3(PI / 2, 0, 0))
	_vis(b, Kit.cylinder_mesh(0.024, 0.03, -1.0, 12), body, Vector3(0, 0.05, -0.43), Vector3(PI / 2, 0, 0))
	_vis(b, Kit.rbox_mesh(Vector3(0.045, 0.05, 0.14), 0.015), dark, Vector3(0, 0.02, 0.12))
	_vis(b, Kit.cylinder_mesh(0.012, 0.06, -1.0, 10), dark, Vector3(0, 0.1, -0.08), Vector3(PI / 2, 0, 0))
	_vis(b, Kit.sphere_mesh(0.008, 8), Kit.flat(Color(0.2, 1.0, 0.3)), Vector3(0, 0.08, -0.02))
	var guard := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.022
	tm.outer_radius = 0.03
	guard.mesh = tm
	guard.material_override = dark
	guard.rotation = Vector3(0, 0, PI / 2)
	guard.position = Vector3(0, -0.005, -0.03)
	b.add_child(guard)


var _box_m: StandardMaterial3D
var _keg_m: StandardMaterial3D
var _keg_mesh: ArrayMesh

func _box_mat() -> StandardMaterial3D:
	if _box_m == null:
		_box_m = Kit.mat(Color(1, 1, 1), 0.85)
		_box_m.vertex_color_use_as_albedo = true
		_box_m.vertex_color_is_srgb = true   # the colours below are picked as sRGB
	return _box_m


## A taped-up cardboard box, one mesh (vertex colours, so a draw call each): brown card, and a
## strip of tape across the top flaps that runs down the front and back.
func _box_mesh(size: Vector3, seed: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 900 + seed
	var card := Color(0.66, 0.49, 0.31).lerp(Color(0.74, 0.58, 0.39), rng.randf())
	var tape := Color(0.8, 0.68, 0.48)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var h := size / 2.0
	# The six sides. Each: normal, and the two axes across it.
	for f: Array in [[Vector3.UP, Vector3.RIGHT, Vector3.BACK], [Vector3.DOWN, Vector3.RIGHT, Vector3.FORWARD],
			[Vector3.RIGHT, Vector3.BACK, Vector3.UP], [Vector3.LEFT, Vector3.FORWARD, Vector3.UP],
			[Vector3.BACK, Vector3.UP, Vector3.RIGHT], [Vector3.FORWARD, Vector3.DOWN, Vector3.RIGHT]]:
		var n: Vector3 = f[0]
		var u: Vector3 = f[1]
		var v: Vector3 = f[2]
		var c := n * h
		var hu := absf(u.dot(h))
		var hv := absf(v.dot(h))
		var shade := card.darkened(0.06) if n.y == 0.0 else card
		_quad(st, c, u * hu, v * hv, n, shade)
	# Tape along the seam between the top flaps, 2.5 mm proud, and down the front and back.
	var tw := 0.024
	_quad(st, Vector3(0, h.y + 0.0025, 0), Vector3(tw, 0, 0), Vector3(0, 0, h.z + 0.0025), Vector3.UP, tape)
	for s: float in [-1.0, 1.0]:
		var drop := minf(0.07, h.y)
		_quad(st, Vector3(0, h.y - drop / 2.0, s * (h.z + 0.0025)), Vector3(tw, 0, 0), Vector3(0, drop / 2.0 + 0.0025, 0), Vector3(0, 0, s), tape)
	return st.commit()


## A rectangle about c, half-extents u and v, facing n, all one colour.
static func _quad(st: SurfaceTool, c: Vector3, u: Vector3, v: Vector3, n: Vector3, col: Color) -> void:
	var p := [c - u - v, c + u - v, c + u + v, c - u + v]
	var order := [0, 1, 2, 0, 2, 3]
	# Godot's front faces are clockwise seen from the front: flip if this winding faces n.
	if ((p[1] as Vector3) - p[0]).cross((p[2] as Vector3) - p[0]).dot(n) > 0.0:
		order = [0, 2, 1, 0, 3, 2]
	for k: int in order:
		st.set_color(col)
		st.set_normal(n)
		st.add_vertex(p[k])


## A stainless half-barrel keg, one mesh (vertex colours, shared by every keg): chimes top and
## bottom, two rolling bands, a domed top with the spear's neck, and a black coupler with its
## handle. Origin at the bottom; 0.41 m across and 0.585 m to the top chime.
func _keg() -> Array:
	if _keg_mesh == null:
		_keg_m = Kit.mat(Color(1, 1, 1), 0.3, 0.6)
		_keg_m.vertex_color_use_as_albedo = true
		_keg_m.vertex_color_is_srgb = true
		var steel := Color(0.86, 0.87, 0.89)
		var dark := Color(0.12, 0.12, 0.13)
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		# The profile (radius, height), from the middle of the underside out, up the side and
		# back in over the top. The domes sit inside the chimes, as on a real keg.
		_lathe(st, [Vector2(0.0, 0.034), Vector2(0.17, 0.03), Vector2(0.186, 0.012), Vector2(0.19, 0.0),
			Vector2(0.2, 0.0), Vector2(0.203, 0.006), Vector2(0.203, 0.058), Vector2(0.197, 0.066),
			Vector2(0.197, 0.13), Vector2(0.205, 0.14), Vector2(0.205, 0.163), Vector2(0.197, 0.173),
			Vector2(0.197, 0.412), Vector2(0.205, 0.422), Vector2(0.205, 0.445), Vector2(0.197, 0.455),
			Vector2(0.197, 0.519), Vector2(0.203, 0.527), Vector2(0.203, 0.579), Vector2(0.2, 0.585),
			Vector2(0.19, 0.585), Vector2(0.186, 0.573), Vector2(0.17, 0.553), Vector2(0.06, 0.566),
			Vector2(0.034, 0.568), Vector2(0.034, 0.58), Vector2(0.0, 0.58)], steel, 28)
		# The coupler on the spear: a black puck, and a handle reaching out to one side.
		_lathe(st, [Vector2(0.0, 0.585), Vector2(0.046, 0.585), Vector2(0.05, 0.59), Vector2(0.05, 0.632),
			Vector2(0.044, 0.638), Vector2(0.0, 0.638)], dark, 16)
		var hc := Vector3(0.075, 0.645, 0.0)
		var hh := Vector3(0.05, 0.009, 0.014)
		for f: Array in [[Vector3.UP, Vector3.RIGHT, Vector3.BACK], [Vector3.DOWN, Vector3.RIGHT, Vector3.FORWARD],
				[Vector3.RIGHT, Vector3.BACK, Vector3.UP], [Vector3.BACK, Vector3.UP, Vector3.RIGHT],
				[Vector3.FORWARD, Vector3.DOWN, Vector3.RIGHT]]:
			var n: Vector3 = f[0]
			var u: Vector3 = f[1]
			var v: Vector3 = f[2]
			_quad(st, hc + n * hh, u * absf(u.dot(hh)), v * absf(v.dot(hh)), n, dark)
		_keg_mesh = st.commit()
	return [_keg_mesh, _keg_m]


## A surface of revolution about +y: profile points (radius, height) in order, the surface
## facing to the right of the direction of travel (outward going up the side). Smooth round
## the axis, a crease at every profile point.
static func _lathe(st: SurfaceTool, prof: Array, col: Color, segs: int) -> void:
	for i in prof.size() - 1:
		var a: Vector2 = prof[i]
		var b: Vector2 = prof[i + 1]
		var d := (b - a).normalized()
		var n2 := Vector2(d.y, -d.x)   # (radial, up)
		for s in segs:
			var t0 := TAU * s / segs
			var t1 := TAU * (s + 1) / segs
			var c0 := Vector3(cos(t0), 0, sin(t0))
			var c1 := Vector3(cos(t1), 0, sin(t1))
			var p := [c0 * a.x + Vector3.UP * a.y, c1 * a.x + Vector3.UP * a.y,
				c1 * b.x + Vector3.UP * b.y, c0 * b.x + Vector3.UP * b.y]
			var nn := [c0 * n2.x + Vector3.UP * n2.y, c1 * n2.x + Vector3.UP * n2.y,
				c1 * n2.x + Vector3.UP * n2.y, c0 * n2.x + Vector3.UP * n2.y]
			var mid := (c0 + c1).normalized() * n2.x + Vector3.UP * n2.y
			var order := [0, 1, 2, 0, 2, 3]
			# Clockwise from the front (Godot's front faces); a pole's corner pair is one point.
			if ((p[1] as Vector3) - p[0]).cross((p[2] as Vector3) - p[0]).dot(mid) > 0.0 \
					or ((p[2] as Vector3) - p[0]).cross((p[3] as Vector3) - p[0]).dot(mid) > 0.0:
				order = [0, 2, 1, 0, 3, 2]
			for k: int in order:
				st.set_color(col)
				st.set_normal(nn[k])
				st.add_vertex(p[k])


## A cocktail glass (extra = liquid colour): stem, bowl, a slice of lime.
func _cocktail_visual(b: Prop, c: Variant) -> void:
	var liquid: Color = c if c is Color else Color(0.95, 0.4, 0.5)
	var glass := Kit.mat(Color(0.85, 0.92, 1.0, 0.3), 0.05)
	_vis(b, Kit.cylinder_mesh(0.032, 0.006, -1.0, 20), glass, Vector3(0, 0.003, 0))
	_vis(b, Kit.cylinder_mesh(0.004, 0.08, -1.0, 8), glass, Vector3(0, 0.045, 0))
	_vis(b, Kit.cylinder_mesh(0.008, 0.075, 0.045, 20), glass, Vector3(0, 0.12, 0))
	var lm := Kit.mat(Color(liquid.r, liquid.g, liquid.b, 0.85), 0.1, 0.0, 0.2)
	_vis(b, Kit.cylinder_mesh(0.008, 0.06, 0.039, 20), lm, Vector3(0, 0.112, 0))
	_vis(b, Kit.cylinder_mesh(0.016, 0.004, -1.0, 12), Kit.mat(Color(0.45, 0.8, 0.2), 0.5), Vector3(0.036, 0.15, 0), Vector3(0, 0, PI / 2))
	_vis(b, Kit.sphere_mesh(0.008, 8), Kit.mat(Color(0.8, 0.05, 0.1), 0.3), Vector3(-0.01, 0.145, 0.01))


## A pint of beer (origin at the bottom): a tall glass widening to the top, golden beer with
## a few bubbles rising in it, and a thick white head that bulges a little over the rim.
func _beer_visual(b: Prop) -> void:
	var glass := Kit.mat(Color(0.88, 0.94, 1.0, 0.22), 0.04)
	var beer := Kit.mat(Color(0.93, 0.6, 0.12), 0.15, 0.0, 0.25)
	var foam := Kit.mat(Color(0.98, 0.96, 0.9), 0.9)
	# The beer, solid and just inside the glass; a thick base of glass under it.
	_vis(b, Kit.cylinder_mesh(0.03, 0.012, 0.031, 20), glass, Vector3(0, 0.006, 0))
	_vis(b, Kit.cylinder_mesh(0.0295, 0.115, 0.0375, 20), beer, Vector3(0, 0.0695, 0))
	_vis(b, Kit.cylinder_mesh(0.0375, 0.022, 0.0395, 20), foam, Vector3(0, 0.138, 0))
	var head := _vis(b, Kit.sphere_mesh(0.0395, 16), foam, Vector3(0, 0.149, 0))
	head.scale = Vector3(1.0, 0.22, 1.0)
	for i in 5:
		var a := TAU * i / 5.0 + 0.4
		_vis(b, Kit.sphere_mesh(0.0025, 6), Kit.mat(Color(1.0, 0.9, 0.6), 0.2), Vector3(cos(a) * 0.022, 0.035 + i * 0.019, sin(a) * 0.022))
	# The glass round it all, a little bigger and taller so its faces never touch the beer's.
	_vis(b, Kit.cylinder_mesh(0.032, 0.154, 0.041, 20), glass, Vector3(0, 0.077, 0))


func _cake_visual(b: Prop) -> void:
	var cream := Kit.mat(Color(0.98, 0.93, 0.84), 0.6)
	var pink := Kit.mat(Color(0.97, 0.66, 0.76), 0.5)
	_vis(b, Kit.cylinder_mesh(0.16, 0.01, -1.0, 28), Kit.mat(Color(0.92, 0.95, 0.98), 0.1, 0.2), Vector3(0, 0.005, 0))
	_vis(b, Kit.cylinder_mesh(0.13, 0.08, -1.0, 28), cream, Vector3(0, 0.05, 0))
	_vis(b, Kit.cylinder_mesh(0.085, 0.06, -1.0, 24), pink, Vector3(0, 0.12, 0))
	var drip := TorusMesh.new()
	drip.inner_radius = 0.118
	drip.outer_radius = 0.136
	drip.rings = 28
	drip.ring_segments = 6
	_vis(b, drip, pink, Vector3(0, 0.088, 0))
	var drip2 := TorusMesh.new()
	drip2.inner_radius = 0.075
	drip2.outer_radius = 0.09
	drip2.rings = 24
	drip2.ring_segments = 6
	_vis(b, drip2, cream, Vector3(0, 0.15, 0))
	for i in 6:
		var a := TAU * i / 6.0
		_vis(b, Kit.sphere_mesh(0.013, 8), Kit.mat(Color(0.85, 0.08, 0.12), 0.35), Vector3(cos(a) * 0.105, 0.098, sin(a) * 0.105))
	for i in 3:
		var a := TAU * i / 3.0 + 0.3
		var pos := Vector3(cos(a) * 0.04, 0.175, sin(a) * 0.04)
		_vis(b, Kit.cylinder_mesh(0.004, 0.05, -1.0, 6), Kit.mat(Color(0.5, 0.75, 1.0), 0.5), pos)
		var f := _vis(b, Kit.sphere_mesh(0.006, 6), Kit.mat(Color(1.0, 0.8, 0.35), 0.9, 0.0, 4.0), pos + Vector3(0, 0.033, 0))
		f.scale = Vector3(0.8, 1.6, 0.8)


func _can_visual(b: Prop, c: Color) -> void:
	var silver := Kit.mat(Color(0.8, 0.8, 0.82), 0.25, 0.9)
	_vis(b, Kit.cylinder_mesh(0.033, 0.1, -1.0, 18), Kit.mat(c, 0.3, 0.5))
	_vis(b, Kit.cylinder_mesh(0.0335, 0.03, -1.0, 18), Kit.mat(Color(0.97, 0.97, 0.95), 0.4), Vector3(0, 0.01, 0))
	_vis(b, Kit.cylinder_mesh(0.029, 0.011, 0.033, 18), silver, Vector3(0, 0.0555, 0))
	_vis(b, Kit.cylinder_mesh(0.033, 0.011, 0.029, 18), silver, Vector3(0, -0.0555, 0))
	_vis(b, Kit.box_mesh(Vector3(0.012, 0.002, 0.022)), silver, Vector3(0, 0.0615, 0.008))


func _meat_visual(b: Prop) -> void:
	b.cook_mat = StandardMaterial3D.new()
	b.cook_mat.albedo_color = RAW[b.kind]
	b.cook_mat.roughness = 0.6
	b.cook_mat.albedo_texture = Kit.tex("carpet")
	b.cook_mat.uv1_triplanar = true
	b.cook_mat.uv1_scale = Vector3(6, 6, 6)
	var top := 0.011
	match b.kind:
		"patty":
			_vis(b, Kit.cylinder_mesh(0.055, 0.022, 0.052, 18), b.cook_mat)
		"sausage":
			_vis(b, Kit.capsule_mesh(0.018, 0.16, 10), b.cook_mat, Vector3.ZERO, Vector3(0, 0, PI / 2))
			top = 0.017
		"steak":
			_vis(b, Kit.rbox_mesh(Vector3(0.15, 0.022, 0.1), 0.008), b.cook_mat)
	b.marks = Node3D.new()
	b.marks.visible = false
	b.add_child(b.marks)
	var mark := Kit.mat(Color(0.08, 0.05, 0.03), 0.8)
	for i in 3:
		_vis(b.marks, Kit.box_mesh(Vector3(0.008, 0.002, 0.08 if b.kind != "sausage" else 0.03)), mark,
			Vector3(-0.03 + i * 0.03, top, 0), Vector3(0, 0.5, 0))


func _marsh_visual(b: Prop) -> void:
	var stick := Kit.mat(Color(0.55, 0.42, 0.28), 0.7)
	_vis(b, Kit.cylinder_mesh(0.005, STICK_L - 0.18, 0.004, 6), stick, Vector3(0, 0, -0.09), Vector3(PI / 2, 0, 0))
	_vis(b, Kit.capsule_mesh(0.013, 0.18, 8), Kit.tmat(Color(0.3, 0.2, 0.12), "bark", 6.0, 0.9, 0.0, false),
		Vector3(0, 0, STICK_L / 2.0 - 0.09), Vector3(PI / 2, 0, 0))
	b.cook_mat = StandardMaterial3D.new()
	b.cook_mat.albedo_color = _toast_color(0.0)
	b.cook_mat.roughness = 0.8
	var m := _vis(b, Kit.cylinder_mesh(0.018, 0.034, -1.0, 12), b.cook_mat, Vector3(0, 0, -STICK_L / 2.0 + 0.03), Vector3(PI / 2, 0, 0))
	b.marks = m


func _bag_visual(b: Prop, c: Color) -> void:
	_vis(b, Kit.rbox_mesh(Vector3(0.15, 0.035, 0.15), 0.016, 2), Kit.tmat(c, "fabric", 12.0, 0.95, 0.0, false))


static func _toast_color(t: float) -> Color:
	if t < 1.0:
		return Color(0.98, 0.97, 0.93).lerp(Color(0.88, 0.64, 0.3), t)
	if t < 1.6:
		return Color(0.88, 0.64, 0.3).lerp(Color(0.42, 0.24, 0.1), (t - 1.0) / 0.6)
	return Color(0.42, 0.24, 0.1).lerp(Color(0.06, 0.05, 0.04), clampf((t - 1.6) / 0.6, 0.0, 1.0))


# ---------------------------------------------------------------- grabbing

func _apply_ownership() -> void:
	var me: int = main.me()
	for b in props:
		if b.hand != null or b.gone_until > 0.0:
			b.freeze = true
		else:
			b.freeze = b.owner_slot != me
		if b.owner_slot != me:
			b.target = b.global_transform


func grab(b: Prop, hand: Node) -> bool:
	var me: int = main.me()
	if b.remote_held and b.owner_slot != me:
		return false
	if b.hand != null and b.hand != hand:
		b.hand.held = null
	b.hand = hand
	b.owner_slot = me
	b.remote_held = false
	b.freeze = true
	b.touched = true
	b.scored = false
	b.send_in = 0.0
	var ht: Transform3D = hand.global_transform
	if b.kind == "marsh":
		# Sticks go in the hand by the handle, pointing where the hand points.
		b.hold = Transform3D(Basis.IDENTITY, ht.affine_inverse() * hand.grab_point() - Vector3(0, 0, STICK_L / 2.0 - 0.08))
	elif b.kind == "blaster":
		# The grip in the palm, the barrel where the hand points.
		b.hold = Transform3D(Basis.IDENTITY, ht.affine_inverse() * hand.grab_point() + Vector3(0, 0.03, 0.0))
	else:
		b.hold = ht.affine_inverse() * b.global_transform
	_send(b)
	return true


func let_go(b: Prop, hand: Node) -> void:
	if b.hand != hand:
		return
	b.hand = null
	if b.kind == "blaster":
		# Blasters live on their hooks at the gallery counter.
		_restore(b)
		b.freeze = false
		_send(b)
		return
	b.freeze = false
	var v: Vector3 = hand.velocity * THROW_BOOST
	b.linear_velocity = v.limit_length(14.0)
	b.angular_velocity = Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) if b.kind != "bag" else Vector3.ZERO
	b.moving_for = 0.0
	_send(b)


func _send(b: Prop) -> void:
	main.send({"t": "pr_b", "i": b.index, "p": Kit.pack_tf(b.global_transform), "v": Kit.pack_v3(b.linear_velocity),
		"held": b.hand != null, "c": snappedf(b.cook, 0.01)})


## Sends an event about a prop to everyone and applies it here (see event_handlers).
func prop_event(b: Prop, e: String) -> void:
	_event(b, e)


## Tells everyone where a prop is now (after moving it from outside, say).
func sync(b: Prop) -> void:
	_send(b)


func _event(b: Prop, e: String) -> void:
	main.send({"t": "pr_e", "i": b.index, "e": e})
	_apply_event(b, e, main.me())


# ---------------------------------------------------------------- simulation

func _physics_process(delta: float) -> void:
	var me: int = main.me()
	var now := Time.get_ticks_msec() / 1000.0
	var sizzling := 0
	var heats := _heat_sources()
	_fuel.clear()
	_flame_pts.clear()
	for b in props:
		# Hidden (burnt, splatted) for a while, then back home.
		if b.gone_until > 0.0:
			if now >= b.gone_until:
				_restore(b)
				if b.owner_slot == me:
					_send(b)
			continue
		if b.hand != null:
			b.global_transform = (b.hand.global_transform as Transform3D) * b.hold
		elif b.owner_slot != me:
			b.target.origin += b.target_v * delta if not b.remote_held else Vector3.ZERO
			# (Most of them sit still: setting the transform of a body already there costs a
			# physics update each tick for nothing.)
			if not b.global_transform.is_equal_approx(b.target):
				b.global_transform = b.global_transform.interpolate_with(b.target, 1.0 - exp(-20.0 * delta))
		# Heat: cooking, toasting, burning.
		var hot := 0.0
		var at := b.tip() if b.kind == "marsh" else b.global_position
		if b.kind in ["patty", "sausage", "steak", "marsh"]:
			for h: Node in heats:
				hot = maxf(hot, h.heat_at(at))
		match b.kind:
			"patty", "sausage", "steak":
				if hot > 0.3:
					sizzling += 1
					b.cook = minf(b.cook + hot * delta / 25.0, 2.2 if b.touched else 0.9)
			"marsh":
				if b.on_fire:
					b.cook = minf(b.cook + delta * 0.35, 2.5)
				else:
					b.cook = minf(b.cook + hot * delta * 0.15, 2.5)
			"log":
				_burn_log(b, heats, delta)
		_show_cook(b)
		if b.owner_slot != me:
			continue
		# Ours: events, rescue, and streaming while it moves.
		var speed := b.linear_velocity.length()
		match b.kind:
			"log":
				if b.cook >= BURN_S + ASH_S:
					_event(b, "ash")
					continue
			"marsh":
				if not b.on_fire:
					b.hot_for = b.hot_for + delta if hot > 0.75 else 0.0
					if b.hot_for > 3.0 or b.cook > 1.75:
						_event(b, "ignite")
				elif b.hand != null and (b.hand.velocity as Vector3).length() > 2.6:
					_event(b, "out")
				if b.hand != null and b.tip().distance_to(_mouth()) < 0.1 and not b.on_fire:
					_eat(b)
			"can", "cocktail", "beer":
				if b.hand != null and now > b.cheers_at and b.global_position.distance_to(_mouth()) < 0.12 \
						and b.global_transform.basis.y.y < 0.5:
					b.cheers_at = now + 4.0
					main.notify("Cheers!")
					b.hand.buzz(0.3, 0.15)
			"bag":
				if not b.scored and b.hand == null:
					for board in _boards:
						var l := board.to_local(b.global_position)
						if absf(l.x) < 0.09 and absf(l.z + 0.37) < 0.09 and l.y < -0.03 and l.y > -0.4:
							b.scored = true
							_event(b, "hole")
		if b.hand == null and not b.freeze:
			_pool_float(b)
		if b.global_position.y < -3.0 or b.global_position.distance_to(b.home.origin) > 80.0:
			if b.kind == "log":
				_event(b, "reserve")   # its rack restocks from the pool
			else:
				_restore(b)
				_send(b)
			continue
		var moving := b.hand != null or (not b.freeze and speed > 0.03)
		b.moving_for = 0.0 if moving else b.moving_for + delta
		b.last_speed = speed
		b.send_in -= delta
		if b.send_in <= 0.0 and b.moving_for < 0.4 and main.has_friends():
			b.send_in = 1.0 / SEND_HZ
			_send(b)
	# Every fire learns what's burning on it (nothing, too, so it dies back down).
	for h: Node in heats:
		if h.has_method("set_fuel"):
			h.set_fuel(_fuel.get(h, 0.0), PackedVector3Array(_flame_pts.get(h, [])))
	_restock(delta)
	if _sizzle:
		var want := -60.0 if sizzling == 0 else -14.0 + 2.0 * minf(sizzling, 5)
		_sizzle.volume_db = lerpf(_sizzle.volume_db, want, minf(delta * 4.0, 1.0))
		if want > -59.0 and not _sizzle.playing:
			_sizzle.play()
		elif sizzling == 0 and _sizzle.playing and _sizzle.volume_db < -50.0:
			_sizzle.stop()


func _mouth() -> Vector3:
	var cam: Node3D = main.camera
	return cam.global_transform * Vector3(0, -0.07, -0.06)


func _show_cook(b: Prop) -> void:
	if b.cook_mat == null or absf(b.cook - b.shown_cook) < 0.01:
		return
	b.shown_cook = b.cook
	if b.kind == "marsh":
		b.cook_mat.albedo_color = _toast_color(b.cook)
		return
	var raw: Color = RAW[b.kind]
	b.cook_mat.albedo_color = raw.lerp(COOKED, clampf(b.cook, 0.0, 1.0)) if b.cook <= 1.0 \
		else COOKED.lerp(CHARRED, clampf(b.cook - 1.0, 0.0, 1.0))
	b.marks.visible = b.cook > 0.35


## Things that land in the pool bob on the surface.
func _pool_float(b: Prop) -> void:
	var pool: Array = main.mansion.anchors["pool"]
	var r: Rect2 = pool[0]
	var water_y: float = pool[1]
	var p := b.global_position
	if r.has_point(Vector2(p.x, p.z)) and p.y < water_y + 0.02:
		var depth := clampf((water_y + 0.02 - p.y) / 0.1, 0.0, 1.0)
		b.apply_central_force(Vector3.UP * b.mass * 9.8 * (0.6 + 1.2 * depth))
		b.linear_velocity *= 0.96
		b.angular_velocity *= 0.95
		if b.on_fire:
			_event(b, "out")


func _eat(b: Prop) -> void:
	var t := b.cook
	var msg := "Raw marshmallow. Toast it near the flames first!"
	if t > 1.9:
		msg = "Charcoal! Crunchy..."
	elif t > 1.3:
		msg = "Nice and crispy"
	elif t > 0.6:
		msg = "Perfectly golden. Mmm!"
	elif t > 0.2:
		msg = "Lightly toasted. Not bad!"
	main.notify(msg + "\n(another one's on the stick)")
	b.hand.buzz(0.4, 0.2)
	_event(b, "eat")


## A log, every physics frame, worked out the same way by everyone from where it is: in a
## fire's bed (and not in a hand) it catches; anywhere else it goes out. While alight it chars
## (cook counts the seconds), feeds its fire and gives the flames somewhere to rise from.
func _burn_log(b: Prop, heats: Array, delta: float) -> void:
	var f: Node = null
	if b.hand == null and not b.remote_held:
		for h: Node in heats:
			if h.has_method("contains") and h.contains(b.global_position):
				f = h
				break
	if f and b.fire == null and b.burn < 0.3:
		# Just put on: a flare and a puff of sparks where it landed.
		f.stoke(0.4)
		f.sparks_at(b.global_position)
	b.fire = f
	b.burn = minf(b.burn + delta / CATCH_S, 1.0) if f else maxf(b.burn - delta / OUT_S, 0.0)
	if b.burn > 0.3:
		b.cook += delta * b.burn
	# Grip: logs settle into a fire rather than rolling out of it.
	b.angular_damp = 6.0 if f else 2.5
	b.linear_damp = 1.0 if f else 0.1
	var charred := clampf(b.cook / CHAR_S, 0.0, 1.0)
	var ashen := clampf((b.cook - BURN_S) / ASH_S, 0.0, 1.0)
	var key := Vector3(snappedf(b.burn, 0.02), snappedf(charred, 0.01), snappedf(ashen, 0.01))
	if key != b.shown_burn:
		b.shown_burn = key
		Firewood.set_burn(b.vis, key.x, key.y, key.z)
		# Burning down: it shrinks as it goes to ash.
		b.vis.scale = Vector3.ONE * (1.0 - 0.5 * key.z)
	if f and b.burn > 0.3:
		_fuel[f] = _fuel.get(f, 0.0) + b.burn * b.vol * (1.0 - ashen)
		var pts: Array = _flame_pts.get(f, [])
		var n := maxi(int(b.half_len * 2.0 / 0.08), 1)
		for k in n:
			var z: float = (float(k) + 0.5) / n * 2.0 - 1.0
			pts.append(b.global_position + b.global_transform.basis.z * (z * b.half_len * 0.9) + Vector3(0, 0.03, 0))
		_flame_pts[f] = pts


## Screenshots: `count` logs from the pool dropped onto the fire nearest `at`, already burning
## and some well charred, as if it had been fed for a while.
func demo_logs(at: Vector3, count: int) -> void:
	var cooks := [20.0, 120.0, 250.0, 420.0, 630.0, 60.0, 330.0, 0.0]
	var n := 0
	for b in props:
		if b.kind != "log" or b.gone_until == 0.0 or n >= count:
			continue
		var a := TAU * n / count
		var off := Vector3(cos(a), 0, sin(a)) * (0.12 + 0.04 * (n % 3))
		_restore(b)
		b.owner_slot = main.me()
		b.global_transform = Transform3D(Basis(Vector3.UP, a + PI / 2) * Basis(Vector3.RIGHT, 0.15 * (n % 2)),
			at + off + Vector3(0, 0.12 + 0.1 * n, 0))
		b.freeze = false
		b.burn = 1.0
		b.cook = cooks[n % cooks.size()]
		n += 1


## The racks' logs in the order they were made, for one slot.
func _slot_logs(slot: int) -> Array[Prop]:
	var out: Array[Prop] = []
	for b in props:
		if b.kind == "log" and b.slot == slot:
			out.append(b)
	return out


## The host keeps the racks stocked: a slot that's been empty a couple of seconds gets a log
## from the pool (logs come back to the pool when they burn away or are lost).
func _restock(delta: float) -> void:
	_restock_in -= delta
	if _restock_in > 0.0:
		return
	_restock_in = 0.5
	var me: int = main.me()
	if me != main.host_slot():
		_empty_for.clear()
		return
	for s: int in _slot_home:
		var at: Vector3 = _slot_home[s]
		var full := false
		var spare: Prop = null
		for b in props:
			if b.kind != "log":
				continue
			if b.gone_until > 0.0:
				if b.slot == s and spare == null:
					spare = b
			elif Vector2(b.global_position.x - at.x, b.global_position.z - at.z).length() < 0.1 \
					and absf(b.global_position.y - at.y) < 0.3:
				full = true
		_empty_for[s] = 0.0 if full else float(_empty_for.get(s, 0.0)) + 0.5
		if _empty_for[s] >= 2.0 and spare:
			_empty_for[s] = 0.0
			send_home(spare)


## Fires and the grill in this player's world (tests run two worlds in one tree).
func _heat_sources() -> Array:
	var out := []
	for h in get_tree().get_nodes_in_group("heat"):
		if main.is_ancestor_of(h):
			out.append(h)
	return out


func _restore(b: Prop) -> void:
	b.last_speed = 0.0
	b.gone_until = 0.0
	b.visible = true
	b.collision_layer = Kit.LAYER_BALL
	b.global_transform = b.home
	b.target = b.home
	b.target_v = Vector3.ZERO
	b.linear_velocity = Vector3.ZERO
	b.angular_velocity = Vector3.ZERO
	b.moving_for = 0.0
	b.send_in = 0.0
	b.touched = false
	b.cook = 0.0
	b.hot_for = 0.0
	_set_fire(b, false)
	if b.kind == "log":
		b.burn = 0.0
		b.fire = null
		b.angular_damp = 2.5
		b.linear_damp = 0.1
	if b.hand == null:
		b.freeze = b.owner_slot != main.me()


func _hide(b: Prop, seconds: float) -> void:
	if b.hand != null:
		b.hand.held = null
		b.hand = null
	b.gone_until = Time.get_ticks_msec() / 1000.0 + seconds
	b.visible = false
	b.freeze = true
	b.collision_layer = 0
	_set_fire(b, false)


func _set_fire(b: Prop, on: bool) -> void:
	b.on_fire = on
	if on and b.flame == null:
		var n := Node3D.new()
		n.position = Vector3(0, 0, -STICK_L / 2.0 + 0.03)
		b.add_child(n)
		b.flame = Fire.small_flame(n, 0.22)
	if b.flame:
		b.flame.emitting = on
	b.hot_for = 0.0


func _apply_event(b: Prop, e: String, from: int) -> void:
	match e:
		"ash":
			# Burnt away: a last puff of sparks, and back to the pool for the racks.
			if b.fire:
				b.fire.sparks_at(b.global_position)
			_hide(b, RESERVE)
		"reserve":
			_hide(b, RESERVE)
		"splat":
			_crumbs(b.global_position)
			_hide(b, 3.0)
		"ignite":
			_set_fire(b, true)
		"out":
			_set_fire(b, false)
		"eat":
			b.cook = 0.0
			_set_fire(b, false)
		"hole":
			main.notify("%s: in the hole!" % main.name_of(from))
		"serve":
			# The bartender has it in her hand: hidden until she sets it down.
			_hide(b, 600.0)
		"show":
			b.gone_until = 0.0
			b.visible = true
			b.collision_layer = Kit.LAYER_BALL
			b.freeze = b.owner_slot != main.me()
		_:
			if event_handlers.has(b.kind):
				(event_handlers[b.kind] as Callable).call(b, e, from)


func _on_cake_hit(_other: Node, b: Prop) -> void:
	if b.owner_slot == main.me() and b.hand == null and b.gone_until == 0.0 and b.last_speed > 3.0:
		_event(b, "splat")


## The splat's crumbs. Their materials and mesh are made once, here: every splat made new ones
## before, so the Quest compiled their shaders (and Kit.safe_lighting's lit copy) the moment the
## cake hit, and the game hung for a moment. Unshaded: tiny crumbs need no lighting.
func _crumb_parts() -> void:
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3.UP
	pm.spread = 80.0
	pm.initial_velocity_min = 1.0
	pm.initial_velocity_max = 3.0
	pm.gravity = Vector3(0, -9.8, 0)
	pm.scale_min = 0.5
	pm.scale_max = 1.5
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
	g.colors = PackedColorArray([Color(0.98, 0.93, 0.84), Color(0.97, 0.66, 0.76), Color(0.98, 0.93, 0.84)])
	var gt := GradientTexture1D.new()
	gt.gradient = g
	pm.color_initial_ramp = gt
	_crumb_pm = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.035, 0.035)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = Kit.soft_texture()
	q.material = m
	_crumb_mesh = q


## A burst of crumbs at `at` that frees itself when it's done. A new node each time (one made
## at startup would be sorted into a room by room_cull and could vanish elsewhere), sharing
## _crumb_parts' resources, so nothing new compiles.
func _make_crumbs(at: Vector3, amount := 40) -> void:
	var p := GPUParticles3D.new()
	p.amount = amount
	p.lifetime = 1.3
	p.one_shot = true
	p.explosiveness = 0.95
	p.local_coords = false
	p.process_material = _crumb_pm
	p.draw_pass_1 = _crumb_mesh
	p.layers = Kit.VIS_ALL
	add_child(p)
	p.global_position = at
	p.emitting = true
	p.finished.connect(p.queue_free)


func _crumbs(at: Vector3) -> void:
	_make_crumbs(at)
	main.notify("SPLAT!")


func _on_tidy() -> void:
	var me: int = main.me()
	for b in props:
		if b.hand != null or (b.remote_held and b.owner_slot != me):
			continue
		if b.kind == "log" and b.slot >= 0 and b != _slot_logs(b.slot)[0]:
			# One log per rack slot; the rest go back to the pool.
			if b.gone_until == 0.0:
				_event(b, "reserve")
			continue
		b.owner_slot = me
		b.remote_held = false
		_restore(b)
		b.freeze = false
		_send(b)


# ---------------------------------------------------------------- network

func handle(msg: Dictionary, from: int) -> void:
	var i := int(msg.get("i", -1))
	match str(msg.get("t", "")):
		"pr_b":
			if i < 0 or i >= props.size():
				return
			var b := props[i]
			if b.hand != null:
				if from < main.me():
					b.hand.held = null
					b.hand = null
				else:
					return
			if b.gone_until > 0.0:
				if b.kind == "bag" and not _corn_on:   # put away here (a late update)
					b.owner_slot = from
					return
				_restore(b)
			b.owner_slot = from
			b.remote_held = bool(msg.get("held", false))
			b.target = Kit.unpack_tf(msg.get("p"), b.global_transform)
			b.target_v = Kit.unpack_v3(msg.get("v"))
			if msg.has("c"):
				b.cook = float(msg["c"])
			b.freeze = true
		"pr_e":
			if i >= 0 and i < props.size():
				_apply_event(props[i], str(msg.get("e", "")), from)
		"pr_full":
			var list: Array = msg.get("props", [])
			for k in mini(list.size(), props.size()):
				var e: Array = list[k]
				var b := props[k]
				if b.hand != null:
					continue
				if b.gone_until > 0.0 and float(e[4]) <= 0.0:
					# Out for them (a log from the pool, say) but hidden here.
					_restore(b)
				b.owner_slot = int(e[0])
				b.remote_held = bool(e[2])
				b.target = Kit.unpack_tf(e[1], b.global_transform)
				b.global_transform = b.target
				b.target_v = Vector3.ZERO
				b.cook = float(e[3])
				if float(e[4]) > 0.0:
					_hide(b, float(e[4]))
				_set_fire(b, bool(e[5]))
			_apply_ownership()


func full_state() -> Dictionary:
	var now := Time.get_ticks_msec() / 1000.0
	var list := []
	for b in props:
		list.append([b.owner_slot, Kit.pack_tf(b.global_transform), b.hand != null or b.remote_held, snappedf(b.cook, 0.01),
			maxf(b.gone_until - now, 0.0) if b.gone_until > 0.0 else 0.0, b.on_fire])
	return {"t": "pr_full", "props": list}


func on_identity_changed(old_id: int, new_id: int) -> void:
	for b in props:
		if b.hand != null or b.owner_slot == old_id:
			b.owner_slot = new_id
		else:
			b.owner_slot = main.host_slot()
		b.remote_held = false
	_apply_ownership()


func on_peer_left(slot: int) -> void:
	var host: int = main.host_slot()
	for b in props:
		if b.owner_slot == slot:
			b.owner_slot = host
			b.remote_held = false
	_apply_ownership()
