extends Node3D
## The pool's splashes: jump (or fall) in and everyone sees a burst of spray and hears it, bigger
## the harder you hit the water. main._vertical() calls enter() when your feet go through the
## water; the pool itself (the drop into it, the ladder out) is mansion.gd's pool_floor(). The
## Debug page's "Splashes" off (on this headset) leaves out the spray: no particles are made.
##
## Messages (prefix "pl"):
##   pl_s  {p: [x, y, z], k: 0..1}   someone hit the water at p, k how hard

const Kit := preload("res://src/core/kit.gd")
const ArcadeKit := preload("res://src/games/arcade/arcade_kit.gd")
const Mansion := preload("res://src/house/mansion.gd")

var main: Node
## How many splashes this headset has had, the last one's strength, and how many of them made
## spray (not with the Debug page's "Splashes" off) (for tests).
var splashes := 0
var last_k := -1.0
var sprays := 0
## Whether your eyes are under the pool's water (a blue-green veil round your head then).
var underwater := false
var _snd: AudioStreamPlayer3D
var _drop_quad: QuadMesh
var _foam_quad: QuadMesh
var _veil: MeshInstance3D


func _ready() -> void:
	_snd = ArcadeKit.player3d(self, Vector3.ZERO, _splash_stream(), -4.0)
	_snd.max_distance = 30.0
	_drop_quad = _quad(0.09)
	_foam_quad = _quad(0.5)


func _process(_delta: float) -> void:
	var cam: Node3D = main.camera
	if cam == null:
		return
	var c := cam.global_position
	var under := c.y < Mansion.WATER_Y and Mansion.POOL.has_point(Vector2(c.x, c.z))
	if under == underwater:
		return
	underwater = under
	if _veil == null:
		_veil = _make_veil(cam)
	_veil.visible = under


## A small sphere round the camera, seen from inside, tinting everything the water's colour.
## Made the first time you go under (after startup, so the room culling leaves it alone).
static func _make_veil(cam: Node3D) -> MeshInstance3D:
	var s := SphereMesh.new()
	s.radius = 0.3
	s.height = 0.6
	s.radial_segments = 12
	s.rings = 6
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_FRONT
	m.albedo_color = Color(0.1, 0.42, 0.52, 0.55)
	var v := MeshInstance3D.new()
	v.mesh = s
	v.material_override = m
	v.layers = Kit.VIS_ALL | Kit.VIS_UPPER
	v.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cam.add_child(v)
	return v


## You went into the water at `at` falling at `speed` m/s: splash here and for everyone.
func enter(at: Vector3, speed: float) -> void:
	var k := clampf((speed - 1.0) / 8.0, 0.1, 1.0)
	splash(at, k)
	main.send({"t": "pl_s", "p": Kit.pack_v3(at), "k": snappedf(k, 0.01)})


## A splash at `at` (on the water), k 0..1 from a step in to a fall off the balcony.
func splash(at: Vector3, k: float) -> void:
	splashes += 1
	last_k = k
	_snd.global_position = at
	_snd.pitch_scale = 1.25 - 0.4 * k
	_snd.volume_db = -14.0 + 13.0 * k
	_snd.play()
	if not spray_on():
		return   # the Debug page's "Splashes" is off: heard, not seen
	sprays += 1
	# The crown: a ring of white spray thrown up round where you went in, falling back.
	var c := _burst(at, 16 + int(24.0 * k), 0.7 + 0.4 * k, _foam_quad)
	var pm := c.process_material as ParticleProcessMaterial
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	pm.emission_ring_axis = Vector3.UP
	pm.emission_ring_radius = 0.3
	pm.emission_ring_inner_radius = 0.25
	pm.emission_ring_height = 0.0
	pm.direction = Vector3.UP
	pm.spread = 14.0
	pm.initial_velocity_min = 1.2 + 1.8 * k
	pm.initial_velocity_max = 1.8 + 2.8 * k
	pm.gravity = Vector3(0, -9.8, 0)
	pm.scale_min = 0.35
	pm.scale_max = 0.7
	pm.color_ramp = _ramp(Color(0.96, 0.99, 1.0), 0.8)
	# Drops thrown higher and further, falling back.
	var d := _burst(at, 20 + int(50.0 * k), 0.9 + 0.4 * k, _drop_quad)
	pm = d.process_material as ParticleProcessMaterial
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.25
	pm.direction = Vector3.UP
	pm.spread = 35.0
	pm.initial_velocity_min = 1.5 + 2.0 * k
	pm.initial_velocity_max = 2.5 + 3.5 * k
	pm.gravity = Vector3(0, -9.8, 0)
	pm.scale_min = 0.6
	pm.scale_max = 1.4
	pm.color_ramp = _ramp(Color(0.9, 0.97, 1.0), 1.0)
	# Foam: a few soft white puffs spreading on the surface.
	var f := _burst(at + Vector3(0, 0.02, 0), 6 + int(6.0 * k), 1.4, _foam_quad)
	pm = f.process_material as ParticleProcessMaterial
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.15
	pm.direction = Vector3(1, 0, 0)
	pm.spread = 180.0
	pm.flatness = 1.0
	pm.initial_velocity_min = 0.3
	pm.initial_velocity_max = 0.6 + 0.6 * k
	pm.damping_min = 0.6
	pm.damping_max = 1.0
	pm.gravity = Vector3.ZERO
	var sc := Curve.new()
	sc.add_point(Vector2(0.0, 0.5))
	sc.add_point(Vector2(1.0, 1.0 + 1.2 * k))
	var sct := CurveTexture.new()
	sct.curve = sc
	pm.scale_curve = sct
	pm.color_ramp = _ramp(Color(0.95, 0.98, 1.0), 0.5)


## Whether splashes show spray: the Debug page's "Splashes" switch (local to this headset).
func spray_on() -> bool:
	var dbg: Variant = main.get("debug")
	return dbg == null or bool(dbg.on.get("splashes", true))


func _burst(at: Vector3, amount: int, life: float, quad: QuadMesh) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = amount
	p.lifetime = life
	p.one_shot = true
	p.explosiveness = 0.9
	p.local_coords = false
	p.process_material = ParticleProcessMaterial.new()
	p.draw_pass_1 = quad
	p.layers = Kit.VIS_ALL | Kit.VIS_UPPER
	main.add_child(p)
	p.global_position = at
	p.emitting = true
	p.finished.connect(p.queue_free)
	return p


## Fades in fast and out slowly.
static func _ramp(c: Color, alpha: float) -> GradientTexture1D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.08, 1.0])
	g.colors = PackedColorArray([Color(c, 0.0), Color(c, alpha), Color(c, 0.0)])
	var gt := GradientTexture1D.new()
	gt.gradient = g
	return gt


static func _quad(size: float) -> QuadMesh:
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


## A splash: a sharp slap of noise, then a rush that falls away, with a few bright drips after.
static func _splash_stream() -> AudioStreamWAV:
	var rate := 22050
	var n := int(rate * 1.3)
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var buf := PackedFloat32Array()
	buf.resize(n)
	var low := 0.0
	var band := 0.0
	for i in n:
		var t := float(i) / rate
		var white := rng.randf_range(-1.0, 1.0)
		low = lerpf(low, white, 0.12)
		band = lerpf(band, white, 0.5)
		var slap := exp(-t * 40.0) * (band - low) * 1.6
		var rush := minf(t * 25.0, 1.0) * exp(-t * 4.0) * low * 1.4
		buf[i] = slap + rush
	# Drips: little rising blips as the spray falls back.
	var t0 := 0.25
	while t0 < 1.1:
		var start := int(t0 * rate)
		var f0 := rng.randf_range(700.0, 1400.0)
		var blen := int(rate * rng.randf_range(0.02, 0.04))
		var amp := rng.randf_range(0.1, 0.25) * (1.2 - t0)
		var ph := 0.0
		for j in blen:
			if start + j >= n:
				break
			var u := float(j) / blen
			ph += TAU * f0 * (1.0 + 0.8 * u) / rate
			buf[start + j] += sin(ph) * amp * sin(PI * u)
		t0 += rng.randf_range(0.04, 0.12)
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		data.encode_s16(i * 2, int(clampf(buf[i], -1.0, 1.0) * 30000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.data = data
	return w


func handle(msg: Dictionary, _from: int) -> void:
	if str(msg.get("t", "")) == "pl_s":
		splash(Kit.unpack_v3(msg.get("p")), clampf(float(msg.get("k", 0.5)), 0.0, 1.0))
	elif str(msg.get("t", "")) == "pl_b":
		_bounce_here(int(msg.get("i", -1)), clampf(float(msg.get("k", 0.5)), 0.0, 1.0))


## You bounced on diving board i (k 0..1): it flexes with a boing, here and for everyone.
func bounce(i: int, k: float) -> void:
	_bounce_here(i, k)
	main.send({"t": "pl_b", "i": i, "k": snappedf(k, 0.01)})


func _bounce_here(i: int, k: float) -> void:
	var sb: Node = main.mansion.springboards if main.mansion else null
	if sb:
		sb.bounce(i, k)


func full_state() -> Dictionary:
	return {}


func on_identity_changed(_old_id: int, _new_id: int) -> void:
	pass


func on_peer_left(_slot: int) -> void:
	pass
