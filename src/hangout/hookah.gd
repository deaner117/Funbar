extends Node3D
## The hookah on the balcony over the patio door (module "hk"): a glass base with water in it, a
## brass stem, a clay bowl with glowing coals and a thin wisp of smoke, and two hoses, each with
## a brass mouthpiece that hangs on the stem (one on each side, so two can smoke at once).
##
## Grab a mouthpiece (grip) and its hose follows it. Hold it to your mouth and you draw on it:
## the water bubbles and the coals glow brighter. Take it away and, a moment later, you breathe
## out a cloud of smoke from your mouth, its size in step with how long you drew (from the
## smallest at MIN_DRAW or less to the biggest at FULL_DRAW). Everyone sees the hoses, the
## bubbling and the puffs. Let go and it goes back on its hook; pull it more than DROP_AT from
## the hookah and it slips out of your hand.
##
## Network: whoever holds a hose streams its mouthpiece (hk_t) and says when they grab and let
## go (hk_g, hk_r) and start and stop drawing (hk_d), each with the hose's index (i); and where
## they breathe out (hk_p). If two grab the same hose at once, the lower slot keeps it.

const Kit := preload("res://src/core/kit.gd")
const ArcadeKit := preload("res://src/games/arcade/arcade_kit.gd")

const HOSES := 2
const HOSE_LEN := 1.6
const DROP_AT := 2.2
const MOUTH := Vector3(0, -0.075, -0.07)   # from the head
const LIPS := 0.09        # the mouthpiece's end this close to your mouth: you're drawing on it
const AWAY := 0.15        # and this far: you've stopped
## The cloud you breathe out grows in step with how long you drew: the smallest for a draw of
## MIN_DRAW or less, the biggest for FULL_DRAW or more.
const MIN_DRAW := 0.2
const FULL_DRAW := 20.0
const EXHALE_AFTER := 0.5
const SEND_HZ := 15.0
## The mouthpiece's ends (its own frame): where your lips go, and where the hose joins.
const TIP_END := Vector3(0, 0, -0.085)
const HOSE_END := Vector3(0, 0, 0.09)
## Hose 0's port on the stem (hose 1's is the same turned half way round the stem).
const PORT := Vector3(0.07, 0.37, 0)
const WATER_Y := 0.16


class Tip extends Node3D:
	var game: Node
	var index := 0

	func grab_distance(p: Vector3) -> float:
		return game.tip_distance(index, p)

	func on_grab(h: Node) -> bool:
		return game.tip_grab(index, h)

	func on_release(h: Node) -> void:
		game.tip_release(index, h)


## One hose and its mouthpiece, and who has it.
class Hose:
	var tip: Tip
	var home: Transform3D       # resting on its hook (in the hookah's frame)
	var port: Vector3           # where the hose leaves the stem, and which way
	var out: Vector3
	var mesh: MeshInstance3D
	var built := Transform3D(Basis(), Vector3(INF, INF, INF))   # the mouthpiece when last built
	var holder: Node = null     # our hand holding it
	var grab_off := Transform3D.IDENTITY
	var remote := -1            # the slot of a friend holding it
	var remote_xf := Transform3D.IDENTITY
	var returning := false
	var drawing := false        # someone is drawing on it right now (us, or the friend holding it)
	var draw_t := 0.0
	var send_in := 0.0


var main: Node
var hoses: Array[Hose] = []
## Puffs breathed out here (ours and friends'), and the size of the last (0..1), for the test.
var puffs := 0
var last_puff_k := -1.0
var _exhale_in := -1.0
var _exhale_k := 0.0
var _coals: StandardMaterial3D
var _glow := 0.0
var _bubbles: Array[Node3D] = []
var _bubble_snd: AudioStreamPlayer3D
var _exhale_snd: AudioStreamPlayer3D
var _t := 0.0


func setup(anchor: Array) -> void:
	position = anchor[0]
	rotation.y = anchor[1]
	var before := Kit.vis_layers
	Kit.vis_layers = Kit.VIS_OUTDOOR
	var brass := Kit.mat(Color(0.78, 0.6, 0.28), 0.28, 0.9)
	# The base: tinted glass round the water.
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.25, 0.6, 0.55, 0.32)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.roughness = 0.08
	glass.metallic_specular = 0.0
	Kit.add_lathe(self, PackedVector2Array([Vector2(0, 0.003), Vector2(0.08, 0.003), Vector2(0.12, 0.04), Vector2(0.135, 0.1),
		Vector2(0.13, 0.17), Vector2(0.1, 0.24), Vector2(0.05, 0.29), Vector2(0.036, 0.315), Vector2(0, 0.315)]), Vector3.ZERO, glass, 28)
	Kit.add_lathe(self, PackedVector2Array([Vector2(0, 0.012), Vector2(0.076, 0.012), Vector2(0.112, 0.045), Vector2(0.125, 0.1),
		Vector2(0.123, WATER_Y), Vector2(0, WATER_Y)]), Vector3.ZERO, Kit.mat(Color(0.1, 0.32, 0.33), 0.2), 24)
	# The stem down into the water, and up from the base to the tray, with a few bulges.
	Kit.add_cylinder(self, 0.008, 0.26, Vector3(0, 0.185, 0), brass, 0, -1.0, 8)
	Kit.add_lathe(self, PackedVector2Array([Vector2(0, 0.305), Vector2(0.046, 0.305), Vector2(0.046, 0.335),
		Vector2(0.03, 0.36), Vector2(0.024, 0.42), Vector2(0.05, 0.46), Vector2(0.024, 0.5), Vector2(0.021, 0.58),
		Vector2(0.04, 0.61), Vector2(0.02, 0.64), Vector2(0.11, 0.646), Vector2(0.125, 0.656), Vector2(0.11, 0.662),
		Vector2(0.02, 0.664), Vector2(0.02, 0.705), Vector2(0, 0.705)]), Vector3.ZERO, brass, 24)
	# The clay bowl, and coals on it.
	Kit.add_lathe(self, PackedVector2Array([Vector2(0, 0.7), Vector2(0.028, 0.7), Vector2(0.05, 0.735), Vector2(0.058, 0.762),
		Vector2(0.052, 0.768), Vector2(0, 0.768)]), Vector3.ZERO, Kit.tmat(Color(0.55, 0.28, 0.18), "plaster", 6.0, 0.8, 0.0, false), 20)
	_coals = Kit.mat(Color(1.0, 0.32, 0.08), 0.9, 0.0, 1.5)
	for c: Vector3 in [Vector3(-0.018, 0, -0.012), Vector3(0.02, 0, -0.006), Vector3(0.0, 0, 0.022)]:
		Kit.add_box(self, Vector3(0.026, 0.016, 0.026), c + Vector3(0, 0.776, 0), _coals, 0, Vector3(0, c.x * 30.0, 0))
	# Bubbles, rising from the stem's foot while someone draws.
	var bubble_m := Kit.mat(Color(0.8, 0.95, 0.95), 0.1)
	for i in 5:
		var b := MeshInstance3D.new()
		b.mesh = Kit.sphere_mesh(0.011, 8)
		b.material_override = bubble_m
		b.layers = Kit.vis_layers
		b.visible = false
		add_child(b)
		_bubbles.append(b)
	# The hoses: hose 0's port on the +x side of the stem and its mouthpiece hung on the front
	# (+z); hose 1 the same turned half way round.
	var hose_m := Kit.mat(Color(0.24, 0.16, 0.3), 0.7)
	var grip := Kit.tmat(Color(0.35, 0.2, 0.1), "grain", 8.0, 0.5, 0.0, false)
	for i in HOSES:
		var turn := Basis(Vector3.UP, PI * i)
		var h := Hose.new()
		h.port = turn * (PORT + Vector3(0.035, 0, 0))
		h.out = turn * Vector3.RIGHT
		h.home = Transform3D(turn * Basis(Vector3.RIGHT, PI / 2.0), turn * Vector3(0, 0.5, 0.075))
		Kit.add_cylinder(self, 0.012, 0.07, turn * (PORT + Vector3(-0.03, 0, 0)), brass, 0, -1.0, 10, Vector3(0, PI * i, PI / 2))
		# The hose, rebuilt as the mouthpiece moves.
		h.mesh = MeshInstance3D.new()
		h.mesh.material_override = hose_m
		h.mesh.layers = Kit.vis_layers
		add_child(h.mesh)
		# The mouthpiece: a brass tube narrowing to the lips' end, with a wooden grip.
		h.tip = Tip.new()
		h.tip.game = self
		h.tip.index = i
		h.tip.add_to_group("grabbable")
		add_child(h.tip)
		h.tip.transform = h.home
		Kit.add_cylinder(h.tip, 0.011, 0.18, Vector3(0, 0, 0.0), brass, 0, 0.006, 12, Vector3(-PI / 2, 0, 0))
		Kit.add_cylinder(h.tip, 0.018, 0.075, Vector3(0, 0, 0.035), grip, 0, 0.016, 14, Vector3(-PI / 2, 0, 0))
		Kit.add_cylinder(h.tip, 0.016, 0.02, Vector3(0, 0, HOSE_END.z - 0.01), brass, 0, -1.0, 12, Vector3(-PI / 2, 0, 0))
		hoses.append(h)
	# A thin wisp of smoke off the coals, always.
	add_child(_wisp())
	_bubble_snd = ArcadeKit.player3d(self, Vector3(0, 0.15, 0), _bubble_stream(), -6.0)
	_exhale_snd = ArcadeKit.player3d(self, Vector3.ZERO, _exhale_stream(), -8.0)
	Kit.vis_layers = before
	for h in hoses:
		_update_hose(h)


## Where hose i's mouthpiece's lips end is now (world).
func tip_end(i := 0) -> Vector3:
	return hoses[i].tip.global_transform * TIP_END


func tip_distance(i: int, p: Vector3) -> float:
	var xf := hoses[i].tip.global_transform
	return Geometry3D.get_closest_point_to_segment(p, xf * TIP_END, xf * HOSE_END).distance_to(p) - 0.03


func tip_grab(i: int, hand: Node) -> bool:
	var h := hoses[i]
	if h.remote >= 0:
		return false
	h.holder = hand
	h.returning = false
	h.grab_off = (hand as Node3D).global_transform.affine_inverse() * h.tip.global_transform
	main.send({"t": "hk_g", "i": i})
	return true


func tip_release(i: int, hand: Node) -> void:
	if hoses[i].holder != hand:
		return
	_let_go(i, true)


func _let_go(i: int, send: bool) -> void:
	var h := hoses[i]
	h.holder = null
	h.returning = true
	_stop_drawing(i, send)
	if send:
		main.send({"t": "hk_r", "i": i})


## Whether we're holding hose i.
func is_held(i := 0) -> bool:
	return hoses[i].holder != null


## Whether anyone is drawing on either hose.
func any_drawing() -> bool:
	for h in hoses:
		if h.drawing:
			return true
	return false


func _process(delta: float) -> void:
	_t += delta
	for i in HOSES:
		var h := hoses[i]
		if h.holder != null:
			h.tip.global_transform = (h.holder as Node3D).global_transform * h.grab_off
			if (h.tip.global_transform * HOSE_END).distance_to(to_global(h.port)) > DROP_AT:
				# Pulled too far: it slips out of your hand.
				h.holder.held = null
				_let_go(i, true)
			else:
				_check_lips(i, delta)
				h.send_in -= delta
				if h.send_in <= 0.0:
					h.send_in = 1.0 / SEND_HZ
					main.send({"t": "hk_t", "i": i, "x": Kit.pack_tf(h.tip.global_transform)})
		elif h.remote >= 0:
			h.tip.global_transform = h.tip.global_transform.interpolate_with(h.remote_xf, minf(1.0, delta * 18.0))
		elif h.returning:
			h.tip.transform = h.tip.transform.interpolate_with(h.home, minf(1.0, delta * 8.0))
			if h.tip.transform.origin.distance_to(h.home.origin) < 0.003:
				h.tip.transform = h.home
				h.returning = false
		_update_hose(h)
	if _exhale_in > 0.0:
		_exhale_in -= delta
		if _exhale_in <= 0.0:
			var head: Transform3D = main.camera.global_transform
			var dir := (-head.basis.z + Vector3(0, -0.25, 0)).normalized()
			var at := head * MOUTH
			puff(at, dir, _exhale_k)
			main.send({"t": "hk_p", "p": _pack(at), "d": _pack(dir), "k": snappedf(_exhale_k, 0.001)})
	# Coals glow up while anyone draws; bubbles rise.
	var on := any_drawing()
	_glow = move_toward(_glow, 1.0 if on else 0.0, delta * (3.0 if on else 1.2))
	_coals.emission_energy_multiplier = 1.5 + 3.5 * _glow + 0.3 * sin(_t * 2.3)
	for i in _bubbles.size():
		var b := _bubbles[i]
		b.visible = on
		if on:
			var k := fposmod(_t * 1.6 + i / float(_bubbles.size()), 1.0)
			b.position = Vector3(0.02 * sin(i * 2.1 + _t * 6.0), 0.055 + k * (WATER_Y - 0.06), 0.02 * cos(i * 1.7))


## Our own mouth on hose i's mouthpiece, or not: start and stop drawing.
func _check_lips(i: int, delta: float) -> void:
	var h := hoses[i]
	var mouth: Vector3 = main.camera.global_transform * MOUTH
	var d := tip_end(i).distance_to(mouth)
	if not h.drawing and d < LIPS:
		_set_drawing(i, true)
		h.draw_t = 0.0
		main.send({"t": "hk_d", "i": i, "on": true})
	elif h.drawing:
		h.draw_t = minf(h.draw_t + delta, FULL_DRAW)
		if d > AWAY:
			_stop_drawing(i, true)


## How big a cloud a draw of t seconds gives (0..1): in step with t, from MIN_DRAW to FULL_DRAW.
static func cloud_size(t: float) -> float:
	return clampf((t - MIN_DRAW) / (FULL_DRAW - MIN_DRAW), 0.0, 1.0)


func _stop_drawing(i: int, send: bool) -> void:
	var h := hoses[i]
	if not h.drawing:
		return
	_set_drawing(i, false)
	if send:
		main.send({"t": "hk_d", "i": i, "on": false})
		# Breathe out a moment later (the bigger draw, if both hoses were at our lips).
		_exhale_k = maxf(cloud_size(h.draw_t), _exhale_k if _exhale_in > 0.0 else 0.0)
		_exhale_in = EXHALE_AFTER
	h.draw_t = 0.0


func _set_drawing(i: int, on: bool) -> void:
	hoses[i].drawing = on
	if any_drawing():
		if not _bubble_snd.playing:
			_bubble_snd.play()
	else:
		_bubble_snd.stop()


## Hose h from its port to its mouthpiece: one smooth tube (no seams at the bends) along a
## curve that leaves the port straight out and goes straight into the mouthpiece's end,
## sagging the more slack it has and lying on the floor rather than going through it. Its ends
## are tucked into the port and the mouthpiece. Rebuilt only when the mouthpiece has moved.
func _update_hose(h: Hose) -> void:
	var xf := h.tip.transform   # in the hookah's frame
	if xf.origin.distance_to(h.built.origin) < 0.002 and xf.basis.z.dot(h.built.basis.z) > 0.9995:
		return
	h.built = xf
	var p0 := h.port
	var p3 := xf * HOSE_END
	var into := xf.basis.z.normalized()   # out of the mouthpiece's hose end
	var reach := p0.distance_to(p3)
	var slack := maxf(HOSE_LEN - reach, 0.0)
	var sag := 0.05 + slack * 0.45
	var lead := clampf(reach * 0.35, 0.06, 0.35)
	var p1 := p0 + h.out * lead
	var p2 := p3 + into * lead
	var path := PackedVector3Array([p0 - h.out * 0.02])
	var n := 24
	for k in n + 1:
		var t := float(k) / n
		var u := 1.0 - t
		var q := p0 * (u * u * u) + p1 * (3.0 * u * u * t) + p2 * (3.0 * u * t * t) + p3 * (t * t * t)
		q.y -= sag * 4.0 * t * u
		# Lie on the floor (the hose's radius over it), easing onto it instead of folding.
		var f := 0.016
		q.y = f + 0.02 * log(1.0 + exp((q.y - f) / 0.02))
		path.append(q)
	path.append(p3 - into * 0.02)
	h.mesh.mesh = Kit.smooth_tube_mesh(path, 0.014, 0.01, 8)


## A cloud of smoke breathed out at `at` along dir; k (0..1) how big: from a small puff to a big,
## long breath out.
func puff(at: Vector3, dir: Vector3, k: float) -> void:
	puffs += 1
	last_puff_k = k
	var p := GPUParticles3D.new()
	p.amount = 6 + int(round(74.0 * k))
	p.lifetime = 2.0 + 3.0 * k
	p.one_shot = true
	p.explosiveness = 0.6 - 0.3 * k   # a big one keeps coming for a few seconds
	p.local_coords = false
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.015 + 0.03 * k
	pm.direction = dir
	pm.spread = 10.0 + 8.0 * k
	pm.initial_velocity_min = 0.25 + 0.45 * k
	pm.initial_velocity_max = 0.5 + 0.8 * k
	pm.damping_min = 0.5
	pm.damping_max = 0.9
	pm.gravity = Vector3(0, 0.06, 0)
	pm.scale_min = 0.5
	pm.scale_max = 1.0
	var sc := Curve.new()
	sc.add_point(Vector2(0.0, 0.25))
	sc.add_point(Vector2(1.0, 1.6 + 1.2 * k))
	var sct := CurveTexture.new()
	sct.curve = sc
	pm.scale_curve = sct
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.1, 1.0])
	g.colors = PackedColorArray([Color(0.92, 0.92, 0.95, 0.0), Color(0.92, 0.92, 0.95, 0.42), Color(0.88, 0.88, 0.92, 0.0)])
	var gt := GradientTexture1D.new()
	gt.gradient = g
	pm.color_ramp = gt
	p.process_material = pm
	p.draw_pass_1 = _smoke_quad(0.12 + 0.14 * k)
	p.layers = Kit.VIS_ALL | Kit.VIS_UPPER
	p.add_to_group("dbg_smoke")   # the Debug page's "Smoke, steam" switch (debug.gd)
	main.add_child(p)
	p.global_position = at
	p.emitting = true
	p.finished.connect(p.queue_free)
	_exhale_snd.global_position = at
	_exhale_snd.pitch_scale = 1.2 - 0.35 * k
	_exhale_snd.volume_db = -14.0 + 8.0 * k
	_exhale_snd.play()


func _wisp() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = 8
	p.lifetime = 3.0
	p.local_coords = false
	p.position = Vector3(0, 0.79, 0)
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.02
	pm.direction = Vector3.UP
	pm.spread = 8.0
	pm.initial_velocity_min = 0.05
	pm.initial_velocity_max = 0.1
	pm.gravity = Vector3(0.02, 0.06, 0.01)
	var sc := Curve.new()
	sc.add_point(Vector2(0.0, 0.3))
	sc.add_point(Vector2(1.0, 1.4))
	var sct := CurveTexture.new()
	sct.curve = sc
	pm.scale_curve = sct
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.2, 1.0])
	g.colors = PackedColorArray([Color(0.9, 0.9, 0.92, 0.0), Color(0.9, 0.9, 0.92, 0.18), Color(0.9, 0.9, 0.92, 0.0)])
	var gt := GradientTexture1D.new()
	gt.gradient = g
	pm.color_ramp = gt
	p.process_material = pm
	p.draw_pass_1 = _smoke_quad(0.09)
	p.layers = Kit.VIS_ALL
	p.add_to_group("dbg_smoke")
	return p


static func _smoke_quad(size: float) -> QuadMesh:
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = Kit.soft_texture()
	q.material = m
	return q


static func _pack(v: Vector3) -> Array:
	return [snappedf(v.x, 0.001), snappedf(v.y, 0.001), snappedf(v.z, 0.001)]


static func _unpack(a: Variant) -> Vector3:
	if not (a is Array) or a.size() < 3:
		return Vector3.ZERO
	return Vector3(float(a[0]), float(a[1]), float(a[2]))




## For screenshots: hose i's mouthpiece held at `at` with someone drawing on it, or back home.
func demo(on: bool, at := Transform3D.IDENTITY, i := 0) -> void:
	var h := hoses[i]
	h.returning = false
	if on:
		h.tip.global_transform = at
		_set_drawing(i, true)
		_glow = 1.0
	else:
		h.tip.transform = h.home
		_set_drawing(i, false)
	_update_hose(h)


# ---------------------------------------------------------------- network

func handle(msg: Dictionary, from: int) -> void:
	var t := str(msg.get("t", ""))
	if t == "hk_p":
		puff(_unpack(msg.get("p")), _unpack(msg.get("d")).normalized(), clampf(float(msg.get("k", 0.5)), 0.0, 1.0))
		return
	if t == "hk_full":
		var hs: Variant = msg.get("h", [])
		if hs is Array:
			for i in mini((hs as Array).size(), HOSES):
				var s := int(hs[i])
				if s >= 0 and s != main.my_slot and hoses[i].holder == null:
					hoses[i].remote = s
		return
	var i := clampi(int(msg.get("i", 0)), 0, HOSES - 1)
	var h := hoses[i]
	match t:
		"hk_g":
			if h.holder != null:
				if from > main.my_slot:
					return   # we had it first (lower slot): they'll hear our hk_g and let go
				h.holder.held = null
				h.holder = null
				_stop_drawing(i, false)
			h.remote = from
			h.returning = false
			h.remote_xf = h.tip.global_transform
		"hk_t":
			if h.remote == from:
				h.remote_xf = Kit.unpack_tf(msg.get("x"), h.remote_xf)
		"hk_r":
			if h.remote == from:
				h.remote = -1
				h.returning = true
				_set_drawing(i, false)
		"hk_d":
			if h.remote == from:
				_set_drawing(i, bool(msg.get("on", false)))


func full_state() -> Dictionary:
	var held := []
	var any := false
	for h in hoses:
		var s: int = main.my_slot if h.holder != null else h.remote
		held.append(s)
		any = any or s >= 0
	return {"t": "hk_full", "h": held} if any else {}


func on_identity_changed(old_id: int, new_id: int) -> void:
	for h in hoses:
		if h.remote == old_id:
			h.remote = new_id


func on_peer_left(slot: int) -> void:
	for i in HOSES:
		var h := hoses[i]
		if h.remote == slot:
			h.remote = -1
			h.returning = true
			_set_drawing(i, false)


# ---------------------------------------------------------------- sounds

## Bubbling water, looped: a quick rising blip for each bubble over a low gurgle.
static func _bubble_stream() -> AudioStreamWAV:
	var rate := 22050
	var n := int(rate * 1.6)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var buf := PackedFloat32Array()
	buf.resize(n)
	var low := 0.0
	for i in n:
		low = lerpf(low, rng.randf_range(-1.0, 1.0), 0.02)
		buf[i] = low * 0.5
	var t0 := 0.0
	while t0 < 1.55:
		var start := int(t0 * rate)
		var f0 := rng.randf_range(260.0, 520.0)
		var blen := int(rate * rng.randf_range(0.025, 0.05))
		var amp := rng.randf_range(0.25, 0.5)
		var ph := 0.0
		for j in blen:
			if start + j >= n:
				break
			var t := float(j) / blen
			ph += TAU * f0 * (1.0 + 1.6 * t) / rate
			buf[start + j] += sin(ph) * amp * sin(PI * t) * (1.0 - t)
		t0 += rng.randf_range(0.02, 0.07)
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		data.encode_s16(i * 2, int(clampf(buf[i], -1.0, 1.0) * 30000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.data = data
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_end = n
	return w


## A long soft breath out: low, smoothed noise that swells and fades.
static func _exhale_stream() -> AudioStreamWAV:
	var rate := 22050
	var n := int(rate * 1.4)
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var data := PackedByteArray()
	data.resize(n * 2)
	var s := 0.0
	for i in n:
		var t := float(i) / rate
		s = lerpf(s, rng.randf_range(-1.0, 1.0), 0.18)
		var env := minf(t / 0.12, 1.0) * exp(-t * 2.2)
		data.encode_s16(i * 2, int(clampf(s * env * 0.9, -1.0, 1.0) * 30000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.data = data
	return w
