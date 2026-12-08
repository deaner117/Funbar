extends Node3D
## The sky: everyone sees the same one, picked on a panel on the patio (outside is the only place
## it shows). Each choice sets the background, the sun (or moon) and the ambient light together.
## Sunset (the original evening sky) and Starry Night are drawn in code; the rest are 4096x2048
## panoramas in models/skies (see CREDITS.md), VRAM-compressed and loaded on a thread when picked,
## one at a time (about 8 MB each on the Quest).
## A painted sun or moon is lined up with the light: the sky is turned (Environment.sky_rotation)
## so it sits at the azimuth the table gives, and the light comes from there.
## Network: "sky_s" {i} picks a sky for everyone; "sky_full" {i} for joiners.

const Kit := preload("res://src/core/kit.gd")
const Button3D := preload("res://src/ui/button3d.gd")

const DIR := "res://models/skies/"
## The panel's thumbnails: one image, 3 x 3 cells in SKIES order (made from --shots views).
const THUMBS := "res://models/skies/thumbs.jpg"
const THUMB := Vector2(0.225, 0.14)   # a thumbnail on the panel (the atlas cells are 384 x 240)
## Depths on the board (its face is at 0.007), 3 mm apart so nothing flickers.
const Z_HOVER := 0.010
const Z_SELECT := 0.013
const Z_THUMB := 0.016

## name; pano: the panorama ("" = drawn in code); uv: where its sun or light is in the image;
## az: the azimuth (degrees, 0 = toward the house, 180 = out over the yard) to turn that to;
## sun: elevation and azimuth of the light when the image has none; then the light's colour and
## energy, the ambient light's colour and energy, and the panorama's brightness.
const SKIES := [
	{"name": "Sunset", "sun": Vector2(18, -20), "color": Color(1.0, 0.75, 0.55), "energy": 1.1,
		"ambient": Color(1.0, 0.93, 0.85), "ambient_energy": 0.45},
	{"name": "Sunny day", "pano": "sunny_sky.jpg", "uv": Vector2(0.806, 0.16), "az": 150.0,
		"color": Color(1.0, 0.97, 0.92), "energy": 1.3, "ambient": Color(0.92, 0.96, 1.0), "ambient_energy": 0.5},
	{"name": "Cloudy day", "pano": "cloudy_day.jpg", "sun": Vector2(60, 150),
		"color": Color(0.9, 0.93, 1.0), "energy": 0.6, "ambient": Color(0.9, 0.93, 1.0), "ambient_energy": 0.58},
	{"name": "Forest", "pano": "forest_clearing.jpg", "uv": Vector2(0.109, 0.246), "az": 140.0,
		"color": Color(1.0, 0.95, 0.85), "energy": 1.25, "ambient": Color(0.95, 0.97, 1.0), "ambient_energy": 0.48},
	{"name": "Savanna", "pano": "savanna.jpg", "uv": Vector2(0.561, 0.211), "az": 160.0,
		"color": Color(1.0, 0.9, 0.75), "energy": 1.3, "ambient": Color(1.0, 0.92, 0.82), "ambient_energy": 0.48},
	{"name": "Northern lights", "pano": "northern_tundra.jpg", "uv": Vector2(0.75, 0.301), "az": 170.0,
		"color": Color(0.55, 0.9, 0.85), "energy": 0.35, "ambient": Color(0.6, 0.7, 0.95), "ambient_energy": 0.32},
	{"name": "City night", "pano": "night_rooftop.jpg", "uv": Vector2(0.625, 0.313), "az": 160.0,
		"color": Color(0.75, 0.8, 1.0), "energy": 0.35, "ambient": Color(0.75, 0.72, 0.8), "ambient_energy": 0.32},
	{"name": "Starry night", "stars": true, "sun": Vector2(35, 160),
		"color": Color(0.7, 0.78, 1.0), "energy": 0.3, "ambient": Color(0.55, 0.62, 0.9), "ambient_energy": 0.3},
	{"name": "Nebula", "pano": "space_nebula.png", "uv": Vector2(0.387, 0.41), "az": 180.0, "depth": true,
		"color": Color(0.6, 0.6, 1.0), "energy": 0.45, "ambient": Color(0.55, 0.55, 0.95), "ambient_energy": 0.32},
]

## A night sky of our own: stars on a grid over a cube's six faces (one chance of a star per
## cell, so it costs a hash per layer per pixel), a faint milky way, and a moon wherever the light
## is. Stars are about a pixel wide and fade instead of shimmering when smaller.
const STARS_SHADER := """
shader_type sky;
uniform vec3 zenith : source_color = vec3(0.006, 0.009, 0.03);
uniform vec3 horizon : source_color = vec3(0.045, 0.06, 0.12);

vec3 hash3(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.xxy + p.yxx) * p.zyx);
}

vec3 star_layer(vec3 d, float n, float chance, float gain) {
	vec3 a = abs(d);
	vec2 uv;
	float face;
	if (a.x >= a.y && a.x >= a.z) { uv = d.zy / a.x; face = sign(d.x); }
	else if (a.y >= a.z) { uv = d.xz / a.y; face = 2.0 + sign(d.y); }
	else { uv = d.xy / a.z; face = 4.0 + sign(d.z); }
	vec2 g = uv * n;
	vec2 cell = floor(g);
	vec3 h = hash3(vec3(cell, face * 7.0 + n));
	if (h.x > chance) {
		return vec3(0.0);
	}
	vec3 k = hash3(vec3(cell.yx, face * 13.0 + n * 0.37));
	vec2 c = cell + 0.25 + 0.5 * h.yz;
	float size = 0.0005 * n;                    // ~0.03 degrees
	float px = min(max(fwidth(g.x), fwidth(g.y)), 0.2);
	float r = clamp(max(size, px * 0.9), 0.0, 0.24);
	float f = smoothstep(r, 0.0, length(g - c)) * (size * size) / (r * r);
	vec3 tint = mix(vec3(1.0, 0.82, 0.65), vec3(0.75, 0.85, 1.0), k.y);
	return tint * f * gain * (0.25 + pow(k.x, 3.0) * 3.0);
}

void sky() {
	vec3 d = EYEDIR;
	vec3 col = mix(horizon, zenith, sqrt(clamp(d.y, 0.0, 1.0)));
	float up = smoothstep(-0.03, 0.15, d.y);
	vec3 mw_n = normalize(vec3(0.35, 0.55, -0.76));
	float band = exp(-pow(dot(d, mw_n) / 0.2, 2.0));
	float clumps = 0.55 + 0.45 * sin(dot(d, vec3(11.0, 5.0, 7.0))) * sin(dot(d, vec3(-4.0, 13.0, 6.0)));
	col += vec3(0.09, 0.1, 0.15) * band * clumps * 0.6 * up;
	vec3 s = star_layer(d, 120.0, 0.25 + 0.35 * band, 1.0) + star_layer(d, 40.0, 0.22, 2.5)
		+ star_layer(d, 13.0, 0.3, 5.0);
	float disc = 0.0;
	if (LIGHT0_ENABLED) {
		float ang = acos(clamp(dot(d, LIGHT0_DIRECTION), -1.0, 1.0));
		float R = 0.022;
		float aa = max(fwidth(ang), 0.0005);
		disc = smoothstep(R + aa, R - aa, ang);
		vec3 o = (d - LIGHT0_DIRECTION) / R;
		float maria = smoothstep(0.1, 0.7, sin(o.x * 4.0 + 1.3) * sin(o.y * 3.5 + o.z * 3.0 - 0.4));
		float limb = sqrt(max(1.0 - (ang * ang) / (R * R), 0.0));
		vec3 moon = vec3(1.0, 0.97, 0.9) * 2.2 * (0.82 - 0.2 * maria) * (0.75 + 0.25 * limb);
		col += vec3(0.5, 0.6, 0.85) * (exp(-ang / 0.05) * 0.12 + exp(-ang / 0.3) * 0.05) * up;
		col = mix(col, moon, disc);
	}
	COLOR = col + s * up * (1.0 - disc);
}
"""

## A sky with "depth" (the Nebula) has layers at different distances, as its source file
## (models/skies/source/space_nebula.glb) has: the same see-through image on two shells round
## the yard, so as you walk or lean the near layer slides over the far one. They're drawn on a
## sphere round your head, not in the sky shader: a sky that reads POSITION is redrawn every frame
## (and its radiance at 256 px). The sphere is one draw call, unshaded, drawn after everything
## opaque so only the sky's pixels run its shader (two reads of the image there instead of the
## sky's one), and the flat panorama stays as the sky behind it. Each eye casts its own rays,
## so the layers are in stereo too.
const DEPTH_SHADER := """
shader_type spatial;
render_mode unshaded, cull_front, fog_disabled, shadows_disabled, skip_vertex_transform;
uniform sampler2D pano : source_color, filter_linear, repeat_enable;
uniform vec3 center;
uniform float r_near;
uniform float r_far;
uniform float g_near;
uniform float g_far;
uniform float yaw;        // the panorama turned, as env.sky_rotation turns the flat sky
uniform float far_yaw;    // the far layer turned against the near one
uniform float drift;      // both layers turning slowly, opposite ways

void vertex() {
	// The mesh is a sphere round the origin; keep it round the camera.
	VERTEX = (VIEW_MATRIX * vec4(CAMERA_POSITION_WORLD + VERTEX, 1.0)).xyz;
}

// Where the ray from o (relative to the centre) along d leaves a shell of radius r, as a direction.
vec3 shell(vec3 o, vec3 d, float r) {
	float b = dot(o, d);
	float t = -b + sqrt(max(b * b - (dot(o, o) - r * r), 0.0));
	return normalize(o + d * t);
}

// The panorama as Godot's PanoramaSkyMaterial maps it (no mipmaps: it's always magnified, and
// textureLod leaves no seam where the angle wraps).
vec3 pano_at(vec3 d, float turn) {
	float u = (atan(d.x, -d.z) + turn) / 6.2831853;
	float v = acos(clamp(d.y, -1.0, 1.0)) / 3.1415927;
	return textureLod(pano, vec2(fract(u), v), 0.0).rgb;
}

void fragment() {
	vec3 eye = (INV_VIEW_MATRIX * vec4(EYE_OFFSET, 1.0)).xyz;
	vec3 d = normalize((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz - eye);
	vec3 o = eye - center;
	ALBEDO = g_near * pano_at(shell(o, d, r_near), yaw + drift)
		+ g_far * pano_at(shell(o, d, r_far), yaw + far_yaw - drift);
}
"""
## The shells' centre: at eye height over the patio steps, where the yard opens out.
const DEPTH_CENTER := Vector3(0, 1.6, 20)
## The sphere drawn round your head: inside the camera's far plane (250 m), beyond everything else.
const DEPTH_RADIUS := 225.0
## The shells' radii in metres and each layer's brightness (set on the headset with the Tune
## page). The file has both layers the same way round, but then near the centre they almost
## coincide and look like a doubled image; turned against each other (DEPTH_FAR_TURN, degrees)
## the far one is another part of the nebula behind the main one. They also turn slowly, opposite
## ways (DEPTH_DRIFT, degrees a minute, each headset on its own).
const DEPTH_NEAR := 120.0
const DEPTH_FAR := 200.0
const DEPTH_NEAR_GAIN := 0.6
const DEPTH_FAR_GAIN := 0.6
const DEPTH_FAR_TURN := 190.0
const DEPTH_DRIFT := 3.0

var main: Node
var current := 0
var _depth: MeshInstance3D
var _depth_angle := 0.0   # radians the drift has turned so far

var _sun: DirectionalLight3D
var _loading := {}   # panorama path -> true while a thread loads it
## Every panel's buttons, in order: the patio's nine, then the upstairs hallway's.
var _buttons: Array[Button3D] = []
## One per panel: {buttons, select, hover, readout}.
var _panels: Array[Dictionary] = []


func setup(anchor: Array, sun: DirectionalLight3D) -> void:
	_sun = sun
	var p := Node3D.new()
	add_child(p)
	p.global_transform = Transform3D(Basis(Vector3.UP, anchor[1]), anchor[0])
	_build_panel(p)
	set_sky(0, true)


## A second panel set into a wall (upstairs.gd cuts the niche): just the board, its face toward
## +z of the anchor's yaw, drawn on `layer` (lit by that place's lights).
func add_wall_panel(anchor: Array, layer: int) -> void:
	var p := Node3D.new()
	add_child(p)
	p.global_transform = Transform3D(Basis(Vector3.UP, anchor[1]), anchor[0])
	var before := Kit.vis_layers
	Kit.vis_layers = layer
	var skip := _board(p, layer)
	Kit.vis_layers = before
	Kit.merge_static(p, skip, func(_q: Vector3) -> String: return "")
	_refresh()


## Shows sky i on this headset (pick() also tells everyone). A panorama not yet loaded is loaded
## on a thread first (now=true loads it at once, for tests and screenshots), and the old sky
## stays up meanwhile.
func set_sky(i: int, now := false) -> void:
	current = clampi(i, 0, SKIES.size() - 1)
	_refresh()
	var s: Dictionary = SKIES[current]
	var path: String = DIR + str(s["pano"]) if s.has("pano") else ""
	if path == "" or now:
		_apply(current, load(path) if path != "" else null)
		return
	if not _loading.has(path):
		ResourceLoader.load_threaded_request(path)
		_loading[path] = true
	_refresh()


func pick(i: int) -> void:
	set_sky(i)
	main.send({"t": "sky_s", "i": current})


func loading() -> bool:
	return not _loading.is_empty()


func _process(_delta: float) -> void:
	# On each panel the hover frame follows whichever button a laser is on.
	for pn: Dictionary in _panels:
		var hovered: Button3D = null
		for b: Button3D in pn["buttons"]:
			if b._hovered:
				hovered = b
		var hv: MeshInstance3D = pn["hover"]
		hv.visible = hovered != null
		if hovered:
			hv.position = Vector3(hovered.position.x, hovered.position.y, Z_HOVER)
	if _depth:
		# The drift: a uniform turned here, as TIME in the shader jumps when it wraps (hourly).
		_depth_angle = fmod(_depth_angle + deg_to_rad(DEPTH_DRIFT) / 60.0 * _delta, TAU)
		(_depth.material_override as ShaderMaterial).set_shader_parameter("drift", _depth_angle)
	if _loading.is_empty():
		return
	for path: String in _loading.keys():
		var st := ResourceLoader.load_threaded_get_status(path)
		if st == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			continue
		_loading.erase(path)
		var tex: Texture2D = ResourceLoader.load_threaded_get(path) if st == ResourceLoader.THREAD_LOAD_LOADED else null
		var s: Dictionary = SKIES[current]
		if s.has("pano") and DIR + str(s["pano"]) == path:
			_apply(current, tex)
	_refresh()


func _apply(i: int, tex: Texture2D) -> void:
	var s: Dictionary = SKIES[i]
	var env: Environment = main.env
	var sky := Sky.new()
	sky.radiance_size = Sky.RADIANCE_SIZE_32
	var rot := 0.0
	var dir := Vector3.UP
	if s.has("uv"):
		# The light comes from the painted sun: its elevation from the image, its azimuth turned to az.
		var uv: Vector2 = s["uv"]
		var az := deg_to_rad(float(s["az"]))
		rot = uv.x * TAU - az
		dir = _dir(rad_to_deg((0.5 - uv.y) * PI), float(s["az"]))
	else:
		var e: Vector2 = s["sun"]
		dir = _dir(e.x, e.y)
	if tex != null:
		var pm := PanoramaSkyMaterial.new()
		pm.panorama = tex
		pm.filter = true
		sky.sky_material = pm
	elif s.get("stars", false):
		var sh := Shader.new()
		sh.code = STARS_SHADER
		var m := ShaderMaterial.new()
		m.shader = sh
		sky.sky_material = m
	else:
		var pm := ProceduralSkyMaterial.new()
		pm.sky_top_color = Color(0.22, 0.32, 0.6)
		pm.sky_horizon_color = Color(0.98, 0.62, 0.38)
		pm.ground_horizon_color = Color(0.6, 0.45, 0.35)
		pm.ground_bottom_color = Color(0.2, 0.22, 0.18)
		pm.sun_angle_max = 20.0
		sky.sky_material = pm
	env.sky = sky
	env.sky_rotation = Vector3(0, rot, 0)
	if _depth:
		_depth.queue_free()
		_depth = null
	if tex != null and s.get("depth", false):
		_depth = _depth_sphere(tex, rot)
	env.ambient_light_color = s["ambient"]
	env.ambient_light_energy = s["ambient_energy"]
	_sun.basis = Basis.looking_at(-dir)
	_sun.light_color = s["color"]
	_sun.light_energy = s["energy"]


## The sphere the layered sky is drawn on (DEPTH_SHADER), made when such a sky is picked, so
## after startup: room_cull leaves it alone, and it's drawn from anywhere the sky shows.
func _depth_sphere(tex: Texture2D, rot: float) -> MeshInstance3D:
	var sm := SphereMesh.new()
	sm.radius = DEPTH_RADIUS
	sm.height = DEPTH_RADIUS * 2.0
	sm.radial_segments = 32
	sm.rings = 16
	sm.custom_aabb = AABB(Vector3.ONE * -1000.0, Vector3.ONE * 2000.0)   # it follows the camera
	var sh := Shader.new()
	sh.code = DEPTH_SHADER
	var m := ShaderMaterial.new()
	m.shader = sh
	m.render_priority = Material.RENDER_PRIORITY_MIN   # after the other opaque things
	m.set_shader_parameter("pano", tex)
	m.set_shader_parameter("center", DEPTH_CENTER)
	m.set_shader_parameter("yaw", rot)
	m.set_shader_parameter("r_near", DEPTH_NEAR)
	m.set_shader_parameter("r_far", DEPTH_FAR)
	m.set_shader_parameter("g_near", DEPTH_NEAR_GAIN)
	m.set_shader_parameter("g_far", DEPTH_FAR_GAIN)
	m.set_shader_parameter("far_yaw", deg_to_rad(DEPTH_FAR_TURN))
	m.set_shader_parameter("drift", 0.0)
	_depth_angle = 0.0
	var mi := MeshInstance3D.new()
	mi.mesh = sm
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.layers = Kit.VIS_OUTDOOR
	add_child(mi)
	return mi


## The direction toward a light at this elevation and azimuth (degrees; azimuth 0 is -z, toward
## the house, and 90 is +x).
static func _dir(elev: float, az: float) -> Vector3:
	var e := deg_to_rad(elev)
	var a := deg_to_rad(az)
	return Vector3(sin(a) * cos(e), sin(e), -cos(a) * cos(e))



func _refresh() -> void:
	for pn: Dictionary in _panels:
		(pn["select"] as MeshInstance3D).position = _cell_pos(current, Z_SELECT)
		(pn["readout"] as Label3D).text = ("SKY: loading %s..." if loading() else "SKY: %s") % SKIES[current]["name"]


# ---------------------------------------------------------------- panel

## Where cell i of the 3 x 3 grid is on the panel's board, at depth z.
static func _cell_pos(i: int, z: float) -> Vector3:
	return Vector3((i % 3 - 1) * 0.24, 0.105 - (i / 3) * 0.155, z)


## A lectern in the arch beside the back door: a white post and a sloping board of sky
## thumbnails. To keep it to a few draw calls, the thumbnails (names included, see
## tests/_skythumbs.gd) are one mesh, the buttons are invisible hit areas over them, and one
## frame behind marks the current sky and another the one a laser points at.
func _build_panel(p: Node3D) -> void:
	var before := Kit.vis_layers
	Kit.vis_layers = Kit.VIS_OUTDOOR
	var white := Kit.mat(Color("f3eee6"), 0.55)
	var dark := Kit.mat(Color(0.08, 0.1, 0.14), 0.6)
	Kit.add_rbox(p, Vector3(0.44, 0.04, 0.32), Vector3(0, 0.02, -0.05), white, 0.015)
	Kit.add_rbox(p, Vector3(0.12, 0.98, 0.12), Vector3(0, 0.51, -0.05), white, 0.03, Kit.LAYER_FURNITURE)
	var head := Node3D.new()
	head.position = Vector3(0, 1.12, 0.0)
	head.rotation.x = -0.6
	p.add_child(head)
	var skip := _board(head, Kit.VIS_OUTDOOR)
	Kit.vis_layers = before
	Kit.merge_static(p, skip, func(_q: Vector3) -> String: return "")


## The board itself on `head` (its face at z 0.007, facing +z): the white back, the dark face,
## the readout, the thumbnails, the buttons over them and the two frames, all drawn on `layer`
## (Kit.vis_layers must be set to it too). Registers the panel; returns what mustn't be merged.
func _board(head: Node3D, layer: int) -> Array:
	var white := Kit.mat(Color("f3eee6"), 0.55)
	var dark := Kit.mat(Color(0.08, 0.1, 0.14), 0.6)
	Kit.add_rbox(head, Vector3(0.84, 0.66, 0.05), Vector3(0, 0, -0.025), white, 0.02)
	Kit.add_box(head, Vector3(0.78, 0.6, 0.01), Vector3(0, 0, 0.002), dark)   # front at z 0.007
	var readout := Kit.add_label(head, "", 0.036, Vector3(0, 0.237, 0.01), 0.0, Color(1.0, 0.9, 0.65))
	readout.layers = layer
	var skip: Array = [readout]
	var buttons: Array[Button3D] = []
	for i in SKIES.size():
		var b := Button3D.new("", THUMB, Color.BLACK, pick.bind(i))
		b.position = _cell_pos(i, Z_THUMB)
		for c: Node in b.get_children():
			if c is VisualInstance3D:
				c.visible = false
		head.add_child(b)
		buttons.append(b)
		_buttons.append(b)
		skip.append(b)
	var sel := _frame(head, THUMB + Vector2(0.012, 0.012), Color(1.0, 0.82, 0.35), layer)
	var hov := _frame(head, THUMB + Vector2(0.024, 0.024), Color(0.75, 0.85, 1.0), layer)
	hov.visible = false
	skip.append_array([sel, hov])
	if ResourceLoader.exists(THUMBS):
		var t := _thumbs(layer)
		head.add_child(t)
		skip.append(t)
	_panels.append({"buttons": buttons, "select": sel, "hover": hov, "readout": readout})
	return skip


func _frame(head: Node3D, size: Vector2, color: Color, layer: int) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = size
	mi.mesh = q
	mi.material_override = Kit.flat(color)
	mi.layers = layer
	head.add_child(mi)
	return mi


## All nine thumbnails as one mesh (one draw call).
func _thumbs(layer: int) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var w := THUMB.x / 2.0
	var h := THUMB.y / 2.0
	for i in SKIES.size():
		var c := _cell_pos(i, Z_THUMB)
		var u0 := (i % 3) / 3.0
		var v0 := (i / 3) / 3.0
		var t := 1.0 / 3.0
		var corners := [Vector3(-w, -h, 0), Vector3(w, -h, 0), Vector3(w, h, 0), Vector3(-w, h, 0)]
		var uvs := [Vector2(u0, v0 + t), Vector2(u0 + t, v0 + t), Vector2(u0 + t, v0), Vector2(u0, v0)]
		for k: int in [0, 1, 2, 0, 2, 3]:
			st.set_normal(Vector3.BACK)
			st.set_uv(uvs[k])
			st.add_vertex(c + corners[k])
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_texture = load(THUMBS)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = m
	mi.layers = layer
	return mi



# ---------------------------------------------------------------- network

func handle(msg: Dictionary, _from: int) -> void:
	match str(msg.get("t", "")):
		"sky_s", "sky_full":
			set_sky(int(msg.get("i", 0)))


func full_state() -> Dictionary:
	return {"t": "sky_full", "i": current}


func on_identity_changed(_old_id: int, _new_id: int) -> void:
	pass


func on_peer_left(_slot: int) -> void:
	pass
