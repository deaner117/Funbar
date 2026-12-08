extends Node3D
## The jukebox in the lounge: a classic arched jukebox with bubble tubes up the sides and over
## the arch, a spinning record and tone arm behind glass, a chrome speaker grille, colour-cycling
## panels and lights that pulse with the beat. Point at a song on the selector and pull the
## trigger to play it.
##
## Music: real recordings bundled in res://music (Kevin MacLeod, incompetech.com, CC BY 4.0;
## see CREDITS.md), plus any MP3s you copy into the Quest's Music folder ("My music", which only
## plays on your own headset). Play/stop and the bundled song choice are shared, so everyone
## hears the same thing.
##
## Speakers round the house play along, in zones (ZoneControl.ZONES): Patio (two on stands by
## the back door), Yard (stands by the hot tub and the cornhole boards), Games Room (four in the
## ceiling, with a volume plate on the wall by the door) and Lounge (the jukebox itself and two
## small speakers on the mantel). Each zone has a level and a mute, shared like the song, set
## from the speakers, the jukebox and the menu's Music page. A speaker only decodes the music
## while its zone is audible and you're within earshot; it joins at the jukebox's position.

const Kit := preload("res://src/core/kit.gd")
const Button3D := preload("res://src/ui/button3d.gd")
const ZoneControl := preload("res://src/ui/zone_control.gd")

const PATIO := 0
const YARD := 1
const GAMES := 2
const LOUNGE := 3
const ZONE_START := 6         # the level everyone starts at
## A zone's volume: DB_MAX at the top level, falling by DB_CURVE per tenfold drop in level, so
## the low levels are far quieter (even 2.5 dB steps left level 1 too loud). Levels 10 / 6 / 3
## / 1 are +6 / -4 / -17.5 / -39 dB.
const DB_MAX := 6.0
const DB_CURVE := 45.0

## file (in res://music), title, style
const SONGS := [
	["Daily Beetle", "Daily Beetle", "50s rock and roll"],
	["Hep Cats", "Hep Cats", "swing"],
	["Funky Chunk", "Funky Chunk", "funk"],
	["Disco Medusae", "Disco Medusae", "disco"],
	["Werq", "Werq", "house"],
	["Night on the Docks - Sax", "Night on the Docks", "late-night sax"],
	["Blue Ska", "Blue Ska", "ska"],
	["Neon Laser Horizon", "Neon Laser Horizon", "synthwave"],
	["Hustle", "Hustle", "disco funk"],
	["Rollin at 5", "Rollin' at 5", "electro jazz"],
	["Local Forecast - Elevator", "Local Forecast", "lounge"],
	["Volatile Reaction", "Volatile Reaction", "rock"],
	["Hot Swing", "Hot Swing", "hot jazz"],
	["Vibe Ace", "Vibe Ace", "hip-hop groove"],
]
const MAX_LOCAL := 10

const TUBE_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled;
uniform float len = 1.6;
uniform vec4 col_a : source_color = vec4(1.0, 0.15, 0.25, 1.0);
uniform vec4 col_b : source_color = vec4(1.0, 0.7, 0.1, 1.0);
uniform float on = 1.0;
uniform float pulse = 0.0;
void fragment() {
	float s = UV.x * len;
	float wave = 0.5 + 0.5 * sin(s * 3.5 - TIME * 1.1);
	vec3 col = mix(col_a.rgb, col_b.rgb, wave);
	float b = 0.0;
	for (int i = 0; i < 4; i++) {
		float fi = float(i);
		float spacing = 0.07 + 0.025 * fi;
		float ss = mod(s - TIME * (0.09 + 0.04 * fi) * on - fi * 0.031, spacing) - spacing * 0.5;
		float da = (fract(UV.y - fi * 0.27 + 0.5) - 0.5) * 0.2;
		float r = length(vec2(ss, da));
		float rad = 0.006 + 0.0025 * fi;
		float ring = smoothstep(rad, rad * 0.75, r) * (1.0 - 0.7 * smoothstep(rad * 0.7, rad * 0.2, r));
		b = max(b, ring);
	}
	float f = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float bright = mix(0.3, 1.0, on) * (0.9 + pulse * 0.5);
	col = mix(col, vec3(1.0), b * 0.85 * on);
	col *= 0.55 + 0.45 * f;
	col += vec3(pow(f, 18.0) * 0.6);
	ALBEDO = col * bright;
}
"""

const GLOW_SHADER := """
shader_type spatial;
render_mode unshaded;
uniform float on = 1.0;
uniform float pulse = 0.0;
uniform float phase = 0.0;
void fragment() {
	float t = TIME * 0.35 + phase;
	vec3 c = 0.55 + 0.45 * cos(6.2831 * (vec3(0.0, 0.33, 0.67) + t + UV.y * 0.6));
	float lines = 0.85 + 0.15 * sin(UV.y * 90.0);
	ALBEDO = c * lines * mix(0.25, 1.0, on) * (0.85 + pulse * 0.6);
}
"""

var main: Node
var playing := false
var song := 0
## Songs in the Quest's Music folder: [title, path].
var local_songs: Array = []
var local_index := -1         # >= 0 while one of my own songs is playing
var remote_local := ""        # a friend's own song (we can't hear it), by title

var _player: AudioStreamPlayer3D
var _streams := {}
var _label: Label3D
var _play_button: Button3D
var _song_buttons: Array[Button3D] = []
var _local_buttons: Array[Button3D] = []
var _tube_mats: Array[ShaderMaterial] = []
var _glow_mats: Array[ShaderMaterial] = []
var _record: Node3D
var _arm: Node3D
var _light: OmniLight3D
var _t := 0.0
## Per zone: level 0..ZoneControl.ZONE_MAX and muted.
var zone_level: Array[int] = [ZONE_START, ZONE_START, ZONE_START, ZONE_START]
var zone_muted: Array[bool] = [false, false, false, false]
## Every ZoneControl (they add themselves), refreshed when a zone changes.
var zone_controls: Array = []
## The speakers (not the jukebox's own player): [AudioStreamPlayer3D, zone, trim dB].
var _speakers: Array = []
## The stand speakers' now-playing labels: [Label3D, idle text].
var _speaker_labels: Array = []
var _now_stream: AudioStream      # what's playing (null when stopped)
var _gate := 0.0
var _spectrum: AudioEffectSpectrumAnalyzerInstance
var _peak := 0.001
var _pulse := 0.0
var _ended_at := -1.0


func _ready() -> void:
	_setup_bus()
	_build_body()
	_build_selector()
	_player = AudioStreamPlayer3D.new()
	_player.position = Vector3(0, 0.45, 0.3)
	# Mostly the lounge's now that the house has speakers in every zone (it carried 40 m).
	_player.unit_size = 4.0
	_player.max_distance = 20.0
	_player.volume_db = zone_db(LOUNGE)
	_player.bus = &"Music"
	_player.finished.connect(_on_finished)
	add_child(_player)
	_refresh()
	_scan_local.call_deferred()


func _setup_bus() -> void:
	var idx := AudioServer.get_bus_index("Music")
	if idx < 0:
		AudioServer.add_bus()
		idx = AudioServer.bus_count - 1
		AudioServer.set_bus_name(idx, "Music")
		AudioServer.set_bus_send(idx, "Master")
		var sa := AudioEffectSpectrumAnalyzer.new()
		sa.fft_size = AudioEffectSpectrumAnalyzer.FFT_SIZE_1024
		AudioServer.add_bus_effect(idx, sa)
	_spectrum = AudioServer.get_bus_effect_instance(idx, 0) as AudioEffectSpectrumAnalyzerInstance


# ---------------------------------------------------------------- the cabinet

## A tube along a path with UV.x running along it (0..1) and UV.y round it, for the bubble shader.
static func _tube_mesh(path: PackedVector3Array, radius: float, sides := 12) -> ArrayMesh:
	var total := 0.0
	var cum := PackedFloat32Array([0.0])
	for k in range(1, path.size()):
		total += path[k].distance_to(path[k - 1])
		cum.append(total)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings: Array = []
	for k in path.size():
		var d := (path[mini(k + 1, path.size() - 1)] - path[maxi(k - 1, 0)]).normalized()
		var n1 := Vector3(0, 0, 1)
		var n2 := d.cross(n1).normalized()
		var ring: Array = []
		for s in sides + 1:
			var a := TAU * s / sides
			var n := n1 * cos(a) + n2 * sin(a)
			ring.append([path[k] + n * radius, n, Vector2(cum[k] / total, float(s) / sides)])
		rings.append(ring)
	for k in path.size() - 1:
		for s in sides:
			var q: Array = [rings[k][s], rings[k + 1][s], rings[k + 1][s + 1], rings[k][s + 1]]
			for idx: int in [0, 1, 2, 0, 2, 3]:
				st.set_normal(q[idx][1])
				st.set_uv(q[idx][2])
				st.add_vertex(q[idx][0])
	return st.commit()


func _build_body() -> void:
	var walnut := Kit.tmat(Color("4a2614"), "grain", 3.0, 0.3)
	var walnut_dark := Kit.tmat(Color("2c160b"), "grain", 3.0, 0.35)
	var chrome := Kit.mat(Color(0.88, 0.89, 0.93), 0.12, 0.65)
	var black := Kit.mat(Color(0.03, 0.03, 0.035), 0.4)
	var cream := Kit.mat(Color(0.96, 0.9, 0.78), 0.4)
	var W := 0.98
	var D := 0.62
	var arch_c := Vector3(0, 1.25, 0)
	var arch_r := 0.45
	# Plinth with a chrome kick plate and four ball feet.
	Kit.add_rbox(self, Vector3(W + 0.04, 0.09, D + 0.04), Vector3(0, 0.07, 0), walnut_dark, 0.02, Kit.LAYER_FURNITURE)
	Kit.add_rbox(self, Vector3(W - 0.06, 0.05, 0.015), Vector3(0, 0.07, D / 2.0 + 0.022), chrome, 0.01)
	var brand := Kit.add_label(self, "W O R L D W I D E", 0.028, Vector3(0, 0.07, D / 2.0 + 0.031), 0.0, Color(0.55, 0.08, 0.08))
	brand.font_size = 48
	for sx: float in [-0.44, 0.44]:
		for sz: float in [-0.26, 0.26]:
			Kit.add_sphere(self, 0.03, Vector3(sx, 0.025, sz), chrome, 0, 10)
	# Body: a box with a half-round arch on top, in walnut.
	Kit.add_rbox(self, Vector3(W, 1.14, D), Vector3(0, 0.68, 0), walnut, 0.03, Kit.LAYER_FURNITURE)
	Kit.add_cylinder(self, arch_r + 0.04, D, arch_c, walnut, 0, -1.0, 40, Vector3(PI / 2, 0, 0))
	# Bubble tubes: up each side and over the arch, meeting at the top.
	var tube_r := 0.034
	var tz := D / 2.0 + 0.005
	for side: float in [-1.0, 1.0]:
		var path := PackedVector3Array()
		var x := side * (W / 2.0 - 0.05)
		path.append(Vector3(x, 0.16, tz))
		path.append(Vector3(x, arch_c.y, tz))
		var r := absf(x)
		for i in range(1, 21):
			var a := PI / 2.0 * float(i) / 20.0
			path.append(Vector3(side * r * cos(a), arch_c.y + r * sin(a), tz))
		var mi := MeshInstance3D.new()
		mi.mesh = _tube_mesh(path, tube_r)
		var m := ShaderMaterial.new()
		m.shader = _shader(TUBE_SHADER)
		var total := 0.0
		for k in range(1, path.size()):
			total += path[k].distance_to(path[k - 1])
		m.set_shader_parameter("len", total)
		if side < 0.0:
			m.set_shader_parameter("col_a", Color(1.0, 0.12, 0.2))
			m.set_shader_parameter("col_b", Color(1.0, 0.65, 0.08))
		else:
			m.set_shader_parameter("col_a", Color(0.1, 0.45, 1.0))
			m.set_shader_parameter("col_b", Color(0.2, 1.0, 0.55))
		mi.material_override = m
		add_child(mi)
		_tube_mats.append(m)
		# Chrome tube clips and an inner chrome bead along the arch.
		for y: float in [0.3, 0.75, 1.15]:
			Kit.add_cylinder(self, tube_r + 0.008, 0.02, Vector3(x, y, tz), chrome, 0, -1.0, 14)
		var bead := PackedVector3Array()
		var ri := r - 0.07
		bead.append(Vector3(side * ri, 1.03, tz - 0.01))
		for i in 21:
			var a := PI / 2.0 * float(i) / 20.0
			bead.append(Vector3(side * ri * cos(a), arch_c.y + ri * sin(a), tz - 0.01))
		var bm := MeshInstance3D.new()
		bm.mesh = Kit.tube_mesh([bead], 0.012, 8)
		bm.material_override = chrome
		add_child(bm)
	# Crown: a chrome crest at the top of the arch.
	Kit.add_lathe(self, PackedVector2Array([Vector2(0, 0.08), Vector2(0.025, 0.07), Vector2(0.05, 0.03), Vector2(0.06, 0.0),
		Vector2(0, 0.0)]), arch_c + Vector3(0, arch_r + 0.02, D / 2.0 - 0.05), chrome, 16)
	# The record dome: a dark backing under the arch, a 45 spinning on a chrome platter with a
	# tone arm, all under a bulging glass dome with a chrome ring.
	var win_c := Vector3(0, 1.3, D / 2.0 + 0.003)
	Kit.add_cylinder(self, 0.29, 0.006, win_c, black, 0, -1.0, 32, Vector3(PI / 2, 0, 0))
	Kit.omni(self, win_c + Vector3(0, 0.12, 0.12), Color(1.0, 0.85, 0.6), 0.3, 0.6)
	var tt := Node3D.new()
	tt.position = Vector3(0, 1.28, D / 2.0 + 0.15)
	tt.rotation.x = 0.9
	add_child(tt)
	Kit.add_cylinder(tt, 0.112, 0.016, Vector3(0, -0.01, 0), chrome, 0, -1.0, 32)
	_record = Node3D.new()
	tt.add_child(_record)
	Kit.add_cylinder(_record, 0.1, 0.004, Vector3.ZERO, Kit.mat(Color(0.02, 0.02, 0.025), 0.25, 0.3), 0, -1.0, 40)
	for rr: float in [0.055, 0.072, 0.088]:
		Kit.add_cylinder(_record, rr, 0.006, Vector3(0, 0.0015, 0), Kit.mat(Color(0.06, 0.06, 0.07), 0.15, 0.4), 0, rr - 0.0015, 40)
	Kit.add_cylinder(_record, 0.035, 0.009, Vector3(0, 0.002, 0), Kit.mat(Color(0.85, 0.12, 0.12), 0.5), 0, -1.0, 24)
	Kit.add_cylinder(_record, 0.008, 0.012, Vector3(0.02, 0.003, 0), cream, 0, -1.0, 8)
	Kit.add_cylinder(_record, 0.003, 0.02, Vector3.ZERO, chrome, 0, -1.0, 8)
	_arm = Node3D.new()
	_arm.position = Vector3(0.13, 0.008, -0.08)
	tt.add_child(_arm)
	Kit.add_cylinder(_arm, 0.014, 0.022, Vector3.ZERO, chrome, 0, -1.0, 12)
	var arm_mesh := MeshInstance3D.new()
	arm_mesh.mesh = Kit.tube_mesh([PackedVector3Array([Vector3(0, 0.014, 0), Vector3(-0.025, 0.018, 0.05), Vector3(-0.055, 0.014, 0.11)])], 0.004, 8)
	arm_mesh.material_override = chrome
	_arm.add_child(arm_mesh)
	Kit.add_box(_arm, Vector3(0.018, 0.009, 0.028), Vector3(-0.058, 0.011, 0.125), black)
	var dome := MeshInstance3D.new()
	dome.mesh = Kit.sphere_mesh(0.285, 32)
	dome.scale = Vector3(1, 1, 0.9)
	dome.position = win_c
	dome.material_override = Kit.mat(Color(0.8, 0.88, 1.0, 0.1), 0.04, 0.0)
	add_child(dome)
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.28
	tm.outer_radius = 0.305
	tm.rings = 40
	tm.ring_segments = 8
	ring.mesh = tm
	ring.rotation.x = PI / 2
	ring.position = win_c + Vector3(0, 0, 0.005)
	ring.material_override = chrome
	add_child(ring)
	# Colour-cycling glass panels beside the grille.
	for side: float in [-1.0, 1.0]:
		_glow_panel(Vector3(0.08, 0.35, 0.01), Vector3(side * 0.35, 0.325, D / 2.0 + 0.006), side)
	# Speaker grille: fabric behind vertical chrome bars, with a chrome diamond emblem.
	Kit.add_box(self, Vector3(0.56, 0.35, 0.01), Vector3(0, 0.325, D / 2.0 + 0.004), Kit.tmat(Color(0.25, 0.1, 0.08), "fabric", 25.0, 0.95))
	for i in 11:
		var x := -0.25 + i * 0.05
		Kit.add_cylinder(self, 0.006, 0.35, Vector3(x, 0.325, D / 2.0 + 0.012), chrome, 0, -1.0, 8)
	Kit.add_rbox(self, Vector3(0.6, 0.025, 0.03), Vector3(0, 0.51, D / 2.0 + 0.012), chrome, 0.01)
	Kit.add_rbox(self, Vector3(0.6, 0.025, 0.03), Vector3(0, 0.14, D / 2.0 + 0.012), chrome, 0.01)
	Kit.add_rbox(self, Vector3(0.11, 0.11, 0.02), Vector3(0, 0.325, D / 2.0 + 0.02), chrome, 0.015, 0, Vector3(0, 0, PI / 4))
	Kit.add_rbox(self, Vector3(0.07, 0.07, 0.022), Vector3(0, 0.325, D / 2.0 + 0.024), Kit.mat(Color(0.75, 0.1, 0.12), 0.3), 0.01, 0, Vector3(0, 0, PI / 4))
	# A coloured light washing the floor and wall, pulsing with the music.
	_light = Kit.omni(self, Vector3(0, 0.9, 0.8), Color(1.0, 0.5, 0.3), 0.0, 4.0)


func _glow_panel(size: Vector3, pos: Vector3, phase: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	var m := ShaderMaterial.new()
	m.shader = _shader(GLOW_SHADER)
	m.set_shader_parameter("phase", phase)
	mi.material_override = m
	mi.position = pos
	add_child(mi)
	_glow_mats.append(m)
	return mi


static var _shaders := {}


static func _shader(code: String) -> Shader:
	if not _shaders.has(code):
		var s := Shader.new()
		s.code = code
		_shaders[code] = s
	return _shaders[code]


## The title strip: one button per song in two columns, the now-playing line and the controls.
func _build_selector() -> void:
	var D := 0.62
	# One title-strip panel, leaning back: now playing, the songs, the controls and the credit.
	var panel := Node3D.new()
	panel.position = Vector3(0, 0.78, D / 2.0 + 0.115)
	panel.rotation.x = -0.45
	add_child(panel)
	Kit.add_rbox(panel, Vector3(0.86, 0.5, 0.05), Vector3(0, 0, -0.03), Kit.mat(Color(0.88, 0.89, 0.93), 0.12, 0.65), 0.015)
	Kit.add_box(panel, Vector3(0.82, 0.46, 0.01), Vector3(0, 0, 0.0), Kit.mat(Color(0.97, 0.94, 0.86), 0.6))
	Kit.add_box(panel, Vector3(0.81, 0.048, 0.018), Vector3(0, 0.204, 0.0), Kit.mat(Color(0.12, 0.08, 0.08), 0.5))
	_label = Kit.add_label(panel, "", 0.024, Vector3(0, 0.205, 0.013), 0.0, Color(1, 0.85, 0.5))
	var rows := ceili(SONGS.size() / 2.0)
	for i in SONGS.size():
		var col := i / rows
		var row := i % rows
		var b := Button3D.new("%s  ·  %s" % [SONGS[i][1], SONGS[i][2]], Vector2(0.39, 0.036), Color(0.55, 0.12, 0.12), _on_song.bind(i))
		b.position = Vector3(-0.2 + col * 0.4, 0.155 - row * 0.041, 0.008)
		panel.add_child(b)
		_song_buttons.append(b)
	var btns := [["Play", Color(0.2, 0.5, 0.3), _on_play], ["Next", Color(0.3, 0.3, 0.5), _on_next],
		["My music", Color(0.45, 0.25, 0.5), _on_my_music]]
	for i in btns.size():
		var b := Button3D.new(btns[i][0], Vector2(0.12, 0.048), btns[i][1], btns[i][2])
		b.position = Vector3(-0.34 + i * 0.125, -0.155, 0.008)
		panel.add_child(b)
		if i == 0:
			_play_button = b
	# The lounge zone's volume: the jukebox and the speakers on the mantel.
	var zc := ZoneControl.new(self, LOUNGE, 0.4, 0.048, true, Color(0.45, 0.12, 0.1))
	zc.position = Vector3(0.19, -0.155, 0.008)
	panel.add_child(zc)
	var credit := Kit.add_label(panel, "Music: Kevin MacLeod (incompetech.com), licensed CC BY 4.0", 0.014, Vector3(0, -0.212, 0.006), 0.0,
		Color(0.35, 0.25, 0.2))
	credit.font_size = 32


# ---------------------------------------------------------------- playing

func _stream(i: int) -> AudioStream:
	if not _streams.has(i):
		var s: AudioStream = load("res://music/%s.mp3" % SONGS[i][0])
		if s is AudioStreamMP3:
			(s as AudioStreamMP3).loop = false
		_streams[i] = s
	return _streams[i]


func _on_song(i: int) -> void:
	set_state(true, i)
	main.send({"t": "jb_s", "on": true, "song": song})


func _on_play() -> void:
	if local_index >= 0:
		local_index = -1
		set_state(false, song)
	else:
		set_state(not playing, song)
	main.send({"t": "jb_s", "on": playing, "song": song})


func _on_next() -> void:
	set_state(true, (song + 1) % SONGS.size())
	main.send({"t": "jb_s", "on": playing, "song": song})


func _on_prev() -> void:
	set_state(true, (song + SONGS.size() - 1) % SONGS.size())
	main.send({"t": "jb_s", "on": playing, "song": song})


## The menu's song list.
func pick_song(i: int) -> void:
	_on_song(i)


## The menu's Play / Stop.
func toggle_play() -> void:
	_on_play()


func next_song() -> void:
	_on_next()


func prev_song() -> void:
	_on_prev()


func my_music() -> void:
	_on_my_music()


# ---------------------------------------------------------------- zones

## A zone's volume in dB (-80 when it's muted or turned right down).
func zone_db(z: int) -> float:
	if zone_muted[z] or zone_level[z] <= 0:
		return -80.0
	return DB_MAX + DB_CURVE * log(float(zone_level[z]) / ZoneControl.ZONE_MAX) / log(10.0)


## Vol - / Vol + on a zone (turning it up also unmutes it), for everyone.
func step_zone(z: int, d: int) -> void:
	set_zone(z, clampi(zone_level[z] + d, 0, ZoneControl.ZONE_MAX), zone_muted[z] and d < 0)
	_send_zone(z)


func toggle_zone_mute(z: int) -> void:
	set_zone(z, zone_level[z], not zone_muted[z])
	_send_zone(z)


func _send_zone(z: int) -> void:
	if main:
		main.send({"t": "jb_z", "z": z, "v": zone_level[z], "m": zone_muted[z]})


## Sets a zone here (no message).
func set_zone(z: int, level: int, muted: bool) -> void:
	if z < 0 or z >= zone_level.size():
		return
	zone_level[z] = clampi(level, 0, ZoneControl.ZONE_MAX)
	zone_muted[z] = muted
	_player.volume_db = zone_db(LOUNGE)
	for s: Array in _speakers:
		(s[0] as AudioStreamPlayer3D).volume_db = zone_db(s[1]) + float(s[2])
	for c: Node in zone_controls:
		c.refresh()
	_update_speakers()


## Where this headset hears from (null when there's no camera yet).
func ear() -> Variant:
	if main == null or main.camera == null or not (main.camera as Node3D).is_inside_tree():
		return null
	return (main.camera as Node3D).global_position


## Starts the speakers that should be playing (an audible zone, the listener in earshot) at the
## jukebox's position, and stops the rest, so far-off and muted ones don't decode the music.
## at: the position to start from, when the jukebox has only just been told to play.
func _update_speakers(at := -1.0) -> void:
	var on := _now_stream != null and _player.playing
	var pos := at if at >= 0.0 else (_player.get_playback_position() if on else 0.0)
	var e: Variant = ear()
	for s: Array in _speakers:
		var p: AudioStreamPlayer3D = s[0]
		var want := on and zone_db(s[1]) > -79.0
		if want and e != null:
			want = p.global_position.distance_to(e) < p.max_distance + 3.0
		if want and not p.playing:
			p.stream = _now_stream
			p.play(pos)
		elif not want and p.playing:
			p.stop()


## The speakers that are playing in a zone (the test reads it).
func speakers_playing(z: int) -> int:
	var n := 0
	for s: Array in _speakers:
		if s[1] == z and (s[0] as AudioStreamPlayer3D).playing:
			n += 1
	return n


func speaker_count(z: int) -> int:
	var n := 0
	for s: Array in _speakers:
		if s[1] == z:
			n += 1
	return n


## Plays the bundled song `s` (or stops), from `from_s` seconds in.
func set_state(on: bool, s: int, from_s := 0.0) -> void:
	var changed := s != song or local_index >= 0 or remote_local != ""
	local_index = -1
	remote_local = ""
	playing = on
	song = clampi(s, 0, SONGS.size() - 1)
	if not playing:
		_stop_all()
	elif changed or not _player.playing:
		_play_all(_stream(song), from_s)
	_refresh()


func _play_all(stream: AudioStream, from_s := 0.0) -> void:
	_now_stream = stream
	_player.stream = stream
	_player.play(from_s)
	for s: Array in _speakers:
		(s[0] as AudioStreamPlayer3D).stop()
	_update_speakers(from_s)


func _stop_all() -> void:
	_now_stream = null
	_player.stop()
	for s: Array in _speakers:
		(s[0] as AudioStreamPlayer3D).stop()


## A song ended: the host moves everyone on to the next one.
func _on_finished() -> void:
	if not playing or local_index >= 0:
		if local_index >= 0:
			_play_local((local_index + 1) % local_songs.size())
		return
	if main.is_host():
		_on_next()


# ---------------------------------------------------------------- my own music

## Looks for MP3s in the Quest's Music folder (Android asks once for permission).
func _scan_local() -> void:
	if OS.get_name() == "Android":
		var perm := "android.permission.READ_MEDIA_AUDIO"
		if not perm in OS.get_granted_permissions() and not "android.permission.READ_EXTERNAL_STORAGE" in OS.get_granted_permissions():
			get_tree().on_request_permissions_result.connect(func(p: String, granted: bool) -> void:
				if granted and (p.ends_with("READ_MEDIA_AUDIO") or p.ends_with("READ_EXTERNAL_STORAGE")):
					_read_local_folder())
			OS.request_permission(perm)
			return
	_read_local_folder()


func _read_local_folder() -> void:
	local_songs.clear()
	var dirs := [OS.get_system_dir(OS.SYSTEM_DIR_MUSIC), OS.get_user_data_dir() + "/music"]
	for d: String in dirs:
		if d == "" or not DirAccess.dir_exists_absolute(d):
			continue
		for f: String in DirAccess.get_files_at(d):
			if f.get_extension().to_lower() == "mp3" and local_songs.size() < 40:
				local_songs.append([f.get_basename(), d.path_join(f)])
	print("Jukebox: %d songs in my music folder" % local_songs.size())


func _on_my_music() -> void:
	if local_songs.is_empty():
		_read_local_folder()
	if local_songs.is_empty():
		main.notify("Copy MP3s into the Quest's Music folder to play your own songs here")
		return
	_play_local((local_index + 1) % local_songs.size())


func _play_local(i: int) -> void:
	var path: String = local_songs[i][1]
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.is_empty():
		main.notify("Couldn't read %s" % path.get_file())
		return
	var s := AudioStreamMP3.new()
	s.data = bytes
	local_index = i
	playing = true
	_play_all(s)
	main.send({"t": "jb_l", "title": local_songs[i][0]})
	_refresh()


# ---------------------------------------------------------------- display

## What's playing, in words (the jukebox, the stand speakers and the menu show it).
func status_text() -> String:
	if local_index >= 0:
		return "My music: %s   (only you can hear this)" % local_songs[local_index][0]
	if remote_local != "":
		return "A friend is playing their own music: %s" % remote_local
	if playing:
		return "Now playing:  %s  (%s)" % [SONGS[song][1], SONGS[song][2]]
	return "Pick a song"


func _refresh() -> void:
	var text := status_text()
	_label.text = text
	_play_button.set_text("Stop" if playing or local_index >= 0 else "Play")
	for i in _song_buttons.size():
		_song_buttons[i].active = playing and local_index < 0 and remote_local == "" and i == song
	for l: Array in _speaker_labels:
		(l[0] as Label3D).text = text if playing or local_index >= 0 else str(l[1])
	if main and main.get("menu") != null:
		main.menu.refresh_music()


func _process(delta: float) -> void:
	_t += delta
	_gate -= delta
	if _gate <= 0.0:
		_gate = 0.25
		_update_speakers()
	var on := 1.0 if (playing or local_index >= 0) else 0.0
	# Beat: bass energy from the music bus, normalised by a slowly falling peak.
	var level := 0.0
	if _spectrum and on > 0.0:
		var m := _spectrum.get_magnitude_for_frequency_range(40.0, 160.0).length()
		_peak = maxf(_peak * (1.0 - delta * 0.25), m)
		level = clampf(m / maxf(_peak, 0.0001), 0.0, 1.0)
	_pulse = maxf(level, _pulse - delta * 4.0)
	for m in _tube_mats:
		m.set_shader_parameter("on", on)
		m.set_shader_parameter("pulse", _pulse)
	for m in _glow_mats:
		m.set_shader_parameter("on", on)
		m.set_shader_parameter("pulse", _pulse)
	var hue := fmod(_t * 0.05, 1.0)
	_light.light_color = Color.from_hsv(hue, 0.6, 1.0)
	_light.light_energy = on * (0.35 + 0.5 * _pulse)
	# Hidden while silent, not just at zero energy, which the renderer may still count against
	# the 8-light limit of every mesh in its reach.
	_light.visible = on > 0.0
	if on > 0.0:
		_record.rotation.y -= delta * TAU * 0.75
	_arm.rotation.y = lerpf(_arm.rotation.y, -0.45 * on, 1.0 - exp(-3.0 * delta))


# ---------------------------------------------------------------- speakers

## A speaker's root, placed in world space (yaw turns its +z front toward its listeners).
func _mount(pos: Vector3, yaw: float) -> Node3D:
	var p := Node3D.new()
	p.top_level = true
	add_child(p)
	p.global_transform = Transform3D(Basis(Vector3.UP, yaw), pos)
	return p


func _add_player(p: Node3D, pos: Vector3, zone: int, trim: float, unit: float, max_d: float) -> AudioStreamPlayer3D:
	var sp := AudioStreamPlayer3D.new()
	sp.position = pos
	sp.unit_size = unit
	sp.max_distance = max_d
	sp.volume_db = zone_db(zone) + trim
	sp.bus = &"Music"
	p.add_child(sp)
	_speakers.append([sp, zone, trim])
	return sp


## One mesh per material for a speaker's static parts (the Quest is draw-call bound); its
## buttons and zone controls light up and move, so they stay as they are.
func _merge(p: Node3D) -> void:
	var skip: Array = []
	for n: Node in p.find_children("*", "", true, false):
		if n.has_method("press") or n is ZoneControl:
			skip.append(n)
	Kit.merge_static(p, skip, func(_q: Vector3) -> String: return "")


## A speaker on a stand (Patio and Yard) that plays whatever the jukebox plays, with Play/Next
## buttons and its zone's volume. pos/yaw in world space, +z of the speaker faces its listeners.
func add_speaker(pos: Vector3, yaw: float, zone := PATIO) -> void:
	var p := _mount(pos, yaw)
	var black := Kit.mat(Color(0.06, 0.06, 0.07), 0.6)
	var grey := Kit.mat(Color(0.18, 0.18, 0.2), 0.8)
	var metal := Kit.mat(Color(0.3, 0.3, 0.32), 0.4, 0.8)
	var before := Kit.vis_layers
	Kit.vis_layers = Kit.VIS_OUTDOOR
	for i in 3:
		var a := TAU * i / 3.0
		var foot := Vector3(sin(a) * 0.38, 0.0, cos(a) * 0.38)
		var leg := MeshInstance3D.new()
		leg.mesh = Kit.tube_mesh([PackedVector3Array([foot, Vector3(0, 0.55, 0)])], 0.012, 6)
		leg.material_override = metal
		leg.layers = Kit.vis_layers
		p.add_child(leg)
	Kit.add_cylinder(p, 0.018, 0.75, Vector3(0, 0.82, 0), metal, 0, -1.0, 8)
	Kit.add_rbox(p, Vector3(0.36, 0.56, 0.3), Vector3(0, 1.45, 0), black, 0.03, Kit.LAYER_FURNITURE)
	Kit.add_rbox(p, Vector3(0.32, 0.5, 0.01), Vector3(0, 1.45, 0.151), Kit.tmat(Color(0.2, 0.2, 0.22), "fabric", 30.0, 0.95), 0.004)
	for c: Array in [[Vector3(0, 1.34, 0.158), 0.11], [Vector3(0, 1.6, 0.158), 0.05]]:
		Kit.add_cylinder(p, c[1], 0.012, c[0], grey, 0, float(c[1]) * 0.8, 20, Vector3(PI / 2, 0, 0))
		Kit.add_sphere(p, float(c[1]) * 0.3, c[0] + Vector3(0, 0, 0.004), black, 0, 10)
	Kit.add_sphere(p, 0.008, Vector3(0.13, 1.7, 0.155), Kit.flat(Color(0.3, 0.7, 1.0)), 0, 6)
	Kit.vis_layers = before
	_add_player(p, Vector3(0, 1.45, 0.15), zone, 1.0, 6.0, 45.0)
	var play := Button3D.new("Play / Stop", Vector2(0.2, 0.06), Color(0.2, 0.5, 0.3), _on_play)
	play.position = Vector3(-0.11, 1.08, 0.04)
	play.rotation.x = -0.5
	p.add_child(play)
	var next := Button3D.new("Next song", Vector2(0.2, 0.06), Color(0.3, 0.3, 0.5), _on_next)
	next.position = Vector3(0.11, 1.08, 0.04)
	next.rotation.x = -0.5
	p.add_child(next)
	var zc := ZoneControl.new(self, zone, 0.42, 0.05)
	zc.position = Vector3(0, 0.995, 0.04)
	zc.rotation.x = -0.5
	p.add_child(zc)
	_speaker_labels.append([Kit.add_label(p, "", 0.035, Vector3(0, 1.8, 0.0), 0.0, Color(1, 0.9, 0.6)),
		"%s speaker" % ZoneControl.ZONES[zone]])
	_merge(p)
	_refresh()


## A small bookshelf speaker (the lounge mantel): walnut, with a woofer and a tweeter behind no
## grille. pos is the middle of its base. (Its controls: add_zone_popup.)
func add_shelf_speaker(pos: Vector3, yaw: float, zone := LOUNGE) -> void:
	var p := _mount(pos, yaw)
	var walnut := Kit.tmat(Color("4a2614"), "grain", 3.0, 0.3)
	var baffle := Kit.mat(Color(0.05, 0.05, 0.055), 0.7)
	var cone := Kit.mat(Color(0.16, 0.16, 0.17), 0.9)
	var cap := Kit.mat(Color(0.08, 0.08, 0.09), 0.4)
	var silver := Kit.mat(Color(0.75, 0.76, 0.8), 0.25, 0.8)
	var brass := Kit.mat(Color(0.75, 0.6, 0.3), 0.3, 0.85)
	var before := Kit.vis_layers
	Kit.vis_layers = Kit.VIS_INDOOR
	var W := 0.15
	var H := 0.24
	var D := 0.17
	var foot := 0.006
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			# 2 mm up into the cabinet, so the faces don't meet.
			Kit.add_cylinder(p, 0.012, foot + 0.002, Vector3(sx * (W / 2.0 - 0.02), (foot + 0.002) / 2.0, sz * (D / 2.0 - 0.02)), baffle, 0, -1.0, 8)
	var mid_y := foot + H / 2.0
	Kit.add_rbox(p, Vector3(W, H, D), Vector3(0, mid_y, 0), walnut, 0.012, Kit.LAYER_FURNITURE)
	# The black front panel, its back set 2 mm into the cabinet.
	var fz := D / 2.0 - 0.002 + 0.003
	Kit.add_rbox(p, Vector3(W - 0.014, H - 0.014, 0.006), Vector3(0, mid_y, fz), baffle, 0.003)
	var face := fz + 0.003
	# Drivers: each ring's back is sunk 2 mm into the panel.
	var woofer := Vector3(0, mid_y - 0.035, face + 0.002)
	Kit.add_cylinder(p, 0.052, 0.008, woofer, silver, 0, 0.05, 24, Vector3(PI / 2, 0, 0))
	Kit.add_cylinder(p, 0.046, 0.012, woofer + Vector3(0, 0, 0.003), cone, 0, 0.03, 24, Vector3(PI / 2, 0, 0))
	Kit.add_sphere(p, 0.018, woofer + Vector3(0, 0, 0.006), cap, 0, 12)
	var tweeter := Vector3(0, mid_y + 0.07, face + 0.001)
	Kit.add_cylinder(p, 0.022, 0.006, tweeter, silver, 0, 0.02, 20, Vector3(PI / 2, 0, 0))
	Kit.add_sphere(p, 0.012, tweeter + Vector3(0, 0, 0.003), cap, 0, 10)
	Kit.add_box(p, Vector3(0.04, 0.008, 0.004), Vector3(0, mid_y - 0.1, face + 0.001), brass)
	Kit.vis_layers = before
	_add_player(p, Vector3(0, mid_y, D / 2.0), zone, -3.0, 2.5, 16.0)
	_merge(p)


## A round speaker set into a ceiling (the games room). pos: the middle of it, on the ceiling.
func add_ceiling_speaker(pos: Vector3, zone := GAMES) -> void:
	var p := _mount(pos, 0.0)
	var before := Kit.vis_layers
	Kit.vis_layers = Kit.VIS_INDOOR
	# A trim ring 2 mm below the ceiling, and the perforated grille 3 mm below that.
	Kit.add_cylinder(p, 0.14, 0.01, Vector3(0, -0.007, 0), Kit.mat(Color(0.42, 0.42, 0.46), 0.4, 0.5), 0, -1.0, 32)
	Kit.add_cylinder(p, 0.118, 0.006, Vector3(0, -0.012, 0), Kit.tmat(Color(0.2, 0.2, 0.22), "fabric", 60.0, 0.7), 0, -1.0, 32)
	Kit.vis_layers = before
	_add_player(p, Vector3(0, -0.1, 0), zone, 0.0, 4.0, 20.0)
	_merge(p)


## A volume plate on a wall for a zone you can't reach (the games room's ceiling speakers).
## pos: on the wall's face, yaw turns its front out of the wall.
func add_zone_plate(pos: Vector3, yaw: float, zone: int, title: String) -> void:
	var p := _mount(pos, yaw)
	var before := Kit.vis_layers
	Kit.vis_layers = Kit.VIS_INDOOR
	Kit.add_rbox(p, Vector3(0.62, 0.2, 0.02), Vector3(0, 0, 0.012), Kit.mat(Color(0.1, 0.1, 0.13), 0.3, 0.3), 0.01)
	Kit.vis_layers = before
	Kit.add_label(p, title, 0.032, Vector3(0, 0.052, 0.025), 0.0, Color(0.3, 0.95, 1.0))
	var zc := ZoneControl.new(self, zone, 0.58, 0.06, false)
	zc.position = Vector3(0, -0.03, 0.03)
	p.add_child(zc)


## A zone's controls floating in the room, shown while you're within `near` metres of them
## (over the lounge's mantel speakers, which are too small to carry their own).
func add_zone_popup(pos: Vector3, yaw: float, zone: int, near := 1.6) -> void:
	var p := _mount(pos, yaw)
	var zc := ZoneControl.new(self, zone, 0.44, 0.05)
	zc.near = near
	p.add_child(zc)


# ---------------------------------------------------------------- network

func handle(msg: Dictionary, _from: int) -> void:
	match str(msg.get("t", "")):
		"jb_s":
			set_state(bool(msg.get("on", false)), int(msg.get("song", 0)))
		"jb_full":
			set_state(bool(msg.get("on", false)), int(msg.get("song", 0)), float(msg.get("pos", 0.0)))
			var zv: Array = msg.get("zv", [])
			var zm: Array = msg.get("zm", [])
			for z in mini(zv.size(), zm.size()):
				set_zone(z, int(zv[z]), bool(zm[z]))
		"jb_z":
			set_zone(int(msg.get("z", -1)), int(msg.get("v", ZONE_START)), bool(msg.get("m", false)))
		"jb_l":
			# A friend plays a song only they have: stop ours and say what they're playing.
			if local_index < 0:
				playing = false
				_stop_all()
				remote_local = str(msg.get("title", "a song"))
				_refresh()


func full_state() -> Dictionary:
	var pos := _player.get_playback_position() + AudioServer.get_time_since_last_mix() if _player.playing else 0.0
	return {"t": "jb_full", "on": playing and local_index < 0, "song": song, "pos": snappedf(pos, 0.01),
		"zv": zone_level.duplicate(), "zm": zone_muted.duplicate()}


func on_identity_changed(_old_id: int, _new_id: int) -> void:
	pass


func on_peer_left(_slot: int) -> void:
	pass
