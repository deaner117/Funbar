extends Node3D
## The jukebox in the lounge: a classic arched jukebox with bubble tubes up the sides and over
## the arch, a spinning record and tone arm behind glass, a chrome speaker grille, colour-cycling
## panels and lights that pulse with the beat. Point at a song on the selector and pull the
## trigger to play it.
##
## Music: real recordings bundled in res://music (Kevin MacLeod, incompetech.com, CC BY 4.0;
## see CREDITS.md), plus each player's own MP3s, from their Quest's Music folder and the
## folders inside it (music_library.gd, up to 3000). What's on is shared: an own song is sent
## to everyone else through the relay while it plays (song_share.gd), and they join it a few
## seconds in. "My music" shuffles your own songs.
##
## The menu's Songs page searches the bundled songs and your own by title, artist or album,
## and plays one now or adds it to the queue. The queue is shared and kept by the host (the
## lowest slot): anyone adds or removes, the host plays the next one when a song ends (the
## owner of an own song says when it has). An empty queue goes on with the next bundled song,
## or another shuffled one of the same player's. A screen on the wall beside the jukebox shows
## the album art (album_art.gd), what's on and what's next.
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
const MusicLibrary := preload("res://src/hangout/music_library.gd")
const SongShare := preload("res://src/hangout/song_share.gd")
const AlbumArt := preload("res://src/hangout/album_art.gd")
const RoomCull := preload("res://src/core/room_cull.gd")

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

const MAX_QUEUE := 100
const BUNDLED_ARTIST := "Kevin MacLeod"

var main: Node
var playing := false
## The bundled song on now (or last).
var song := 0
## The song on now ({} before one is picked): id (unique per play), o (the owner's slot, -1 for
## a bundled song), b (bundled index or -1), h (an own song's hash), n (its bytes), ti, ar, al.
var current := {}
## The songs up next (entries like `current`), the same on every headset.
var queue: Array = []
## My own songs (see MusicLibrary.scan). Only their names and paths are kept; a song's file is
## read when it starts, so a big library costs little memory.
var library: Array = []
var scanning := false
## Where to look for my songs ([] = the Quest's Music folder and user://music).
var music_dirs: Array = []
var share: SongShare
var art: AlbumArt

var _by_hash := {}             # hash -> library song
var _cur_bytes := PackedByteArray()   # the song on now's file (to send to a friend who asks)
var _start_ms := 0             # when `current` was (or would have been) at 0 s
var _wait := ""                # why the song on now isn't playing here: "loading" or "too big"
var _asked_ms := 0
var _ids := 0
var _played: Array = []        # my songs shuffled lately (hashes), not picked again soon
var _fails := 0                # my songs that couldn't be read, in a row
var _scan_task := -1
var _asked_all_files := false   # asked Android for "All files access" (_ask_all_files)

var _player: AudioStreamPlayer3D
var _streams := {}
var _label: Label3D
var _play_button: Button3D
var _song_buttons: Array[Button3D] = []
var _board_title: Label3D
var _board_artist: Label3D
var _board_status: Label3D
var _board_next: Label3D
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
## Where the music is heard from: every speaker and the jukebox itself, each
## [Node3D, zone, trim dB, unit_size, reach]. The song plays once, on _player (_mix).
var _speakers: Array = []
var _heard: Array[int] = [0, 0, 0, 0]   # per zone, the speakers in earshot now (_mix)
## The stand speakers' now-playing labels: [Label3D, idle text].
var _speaker_labels: Array = []
var _now_stream: AudioStream      # what's playing (null when stopped)
var _gate := 0.0
var _spectrum: AudioEffectSpectrumAnalyzerInstance
var _lowpass: AudioEffectLowPassFilter   # on the Music bus: _mix's muffling
var _muffle := log(CLEAR_HZ)              # the cutoff now (log Hz), eased toward its target
var _speaker_rooms: Array[int] = []       # each speaker's room (room_cull's index; -1 outdoors)
var _peak := 0.001
var _pulse := 0.0
var _ended_at := -1.0


func _ready() -> void:
	_setup_bus()
	art = AlbumArt.new()
	art.online = not (main != null and main.get("test_mode") == true)
	add_child(art)
	share = SongShare.new()
	share.main = main
	share.song_ready.connect(_on_song_ready)
	add_child(share)
	_build_body()
	_build_selector()
	_build_board()
	# The one player the song plays on, for every speaker (_mix aims and turns it each frame).
	# Distance is _mix's to work out, so Godot's own fall-off and its muffling are off.
	_player = AudioStreamPlayer3D.new()
	_player.top_level = true
	_player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
	_player.attenuation_filter_db = 0.0
	_player.max_distance = 0.0
	_player.volume_db = -80.0
	_player.bus = &"Music"
	_player.finished.connect(_on_finished)
	add_child(_player)
	# The jukebox is a speaker of the lounge's too (it carried 20 m when it had its own player).
	var own := Node3D.new()
	own.position = Vector3(0, 0.45, 0.3)
	add_child(own)
	_speakers.append([own, LOUNGE, 0.0, 4.0, 20.0])
	_refresh()
	if not (main != null and main.get("test_mode") == true):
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
	# The muffling (_mix), after the analyser so the jukebox's beat still sees the bass.
	for k in AudioServer.get_bus_effect_count(idx):
		if AudioServer.get_bus_effect(idx, k) is AudioEffectLowPassFilter:
			_lowpass = AudioServer.get_bus_effect(idx, k)
	if _lowpass == null:
		_lowpass = AudioEffectLowPassFilter.new()
		_lowpass.db = AudioEffectFilter.FILTER_24DB
		AudioServer.add_bus_effect(idx, _lowpass)
	_lowpass.cutoff_hz = CLEAR_HZ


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


## The now-playing screen on the wall to the jukebox's right: the album art, the song, what's
## next, and Search songs (opens the menu's Songs page), Skip and My music (shuffles your own).
func _build_board() -> void:
	var b := Node3D.new()
	# The lounge's north wall face is 0.38 m behind the jukebox's anchor; 2 mm off it.
	b.position = Vector3(1.25, 1.5, -0.378)
	b.scale = Vector3.ONE * 1.3
	add_child(b)
	Kit.add_rbox(b, Vector3(0.76, 0.52, 0.03), Vector3(0, 0, 0.015), Kit.tmat(Color("4a2614"), "grain", 3.0, 0.3), 0.012)
	Kit.add_box(b, Vector3(0.72, 0.48, 0.01), Vector3(0, 0, 0.034), Kit.mat(Color(0.04, 0.04, 0.06), 0.5))
	var chrome := Kit.mat(Color(0.88, 0.89, 0.93), 0.12, 0.65)
	Kit.add_box(b, Vector3(0.316, 0.316, 0.006), Vector3(-0.17, 0.02, 0.041), chrome)
	var skip: Array = []
	for t: Array in [["Search songs", Vector2(0.22, 0.055), Vector3(-0.21, -0.195, 0.047), Color(0.2, 0.35, 0.6), open_search],
			["Skip", Vector2(0.12, 0.055), Vector3(-0.02, -0.195, 0.047), Color(0.3, 0.3, 0.5), _on_next],
			["My music", Vector2(0.22, 0.055), Vector3(0.19, -0.195, 0.047), Color(0.45, 0.25, 0.5), _on_my_music]]:
		var btn := Button3D.new(t[0], t[1], t[3], t[4])
		btn.position = t[2]
		b.add_child(btn)
		skip.append(btn)
	Kit.merge_static(b, skip, func(_q: Vector3) -> String: return "")
	# The art, 2 mm in front of its chrome mount, after the merge (its texture changes).
	var quad := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(0.3, 0.3)
	quad.mesh = qm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_texture = art.texture
	quad.material_override = m
	quad.position = Vector3(-0.17, 0.02, 0.046)
	b.add_child(quad)
	Kit.add_label(b, "NOW PLAYING", 0.02, Vector3(0, 0.215, 0.041), 0.0, Color(1, 0.75, 0.4))
	_board_title = _column_label(b, 0.032, Vector3(0.01, 0.185, 0.041), Color(1, 0.95, 0.85))
	_board_artist = _column_label(b, 0.022, Vector3(0.01, 0.105, 0.041), Color(0.85, 0.8, 0.75))
	_board_status = _column_label(b, 0.017, Vector3(0.01, 0.06, 0.041), Color(0.6, 0.75, 0.9))
	_board_next = _column_label(b, 0.019, Vector3(0.01, 0.015, 0.041), Color(0.85, 0.85, 0.85))


## A left-aligned label 0.33 m wide in the board's right column, its top-left corner at pos (a
## left-aligned Label3D's text starts at its position).
func _column_label(parent: Node3D, height: float, pos: Vector3, color: Color) -> Label3D:
	var l := Kit.add_label(parent, "", height, pos, 0.0, color)
	l.width = 0.33 / l.pixel_size
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	l.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	return l


## Opens the menu on its Songs page, ready to type.
func open_search() -> void:
	if main and main.get("menu") != null:
		main.menu.open_library(main.camera.global_transform, true)


# ---------------------------------------------------------------- playing

func _stream(i: int) -> AudioStream:
	if not _streams.has(i):
		var s: AudioStream = load("res://music/%s.mp3" % SONGS[i][0])
		if s is AudioStreamMP3:
			(s as AudioStreamMP3).loop = false
		_streams[i] = s
	return _streams[i]


## A new id for a song played or queued (unique in the room: my slot and a count).
func _new_id() -> String:
	_ids += 1
	return "%d.%d" % [main.me() if main else 0, _ids]


## An entry (see `current`) for bundled song i.
func bundled_entry(i: int) -> Dictionary:
	i = clampi(i, 0, SONGS.size() - 1)
	return {"id": _new_id(), "o": -1, "b": i, "h": 0, "n": 0, "ti": SONGS[i][1], "ar": BUNDLED_ARTIST, "al": SONGS[i][2]}


## An entry for a song of my library (from search or library).
func own_entry(s: Dictionary) -> Dictionary:
	return {"id": _new_id(), "o": main.me(), "b": -1, "h": int(s.h), "n": int(s.n), "ti": str(s.ti), "ar": str(s.ar), "al": str(s.al)}


## An entry for a search result (one of mine or a bundled song).
func entry_for(r: Dictionary) -> Dictionary:
	return own_entry(r) if r.has("p") else bundled_entry(int(r.b))


func _on_song(i: int) -> void:
	play_entry(bundled_entry(i))


## Play / Stop, for everyone. Play starts the last song again (or a bundled one, if the last was
## a friend's who has gone).
func _on_play() -> void:
	if playing:
		_apply_now(current, false)
		main.send({"t": "jb_now", "e": current, "on": false})
	elif current.is_empty() or (int(current.get("b", -1)) < 0 and not _is_mine(current) and not main.avatars.has(int(current.get("o", -1)))):
		play_entry(bundled_entry(song))
	else:
		var e := current.duplicate()
		e["id"] = _new_id()
		play_entry(e)


## Next: the queue's first song, else what comes after this one (the host decides).
func _on_next() -> void:
	if main.is_host():
		_advance(str(current.get("id", "")))
	else:
		main.send({"t": "jb_skip", "id": str(current.get("id", ""))})


func _on_prev() -> void:
	play_entry(bundled_entry((song + SONGS.size() - 1) % SONGS.size()))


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


## Plays `e` now, for everyone (anyone can).
func play_entry(e: Dictionary) -> void:
	_apply_now(e, true)
	main.send({"t": "jb_now", "e": e, "on": true})


# ---------------------------------------------------------------- the queue

## Adds a song to the end of the queue (it plays now if nothing is on).
func enqueue(e: Dictionary) -> void:
	e = e.duplicate()
	e["id"] = _new_id()
	if main.is_host():
		_queue_add(e)
	else:
		main.send({"t": "jb_qa", "e": e})
	main.notify("Added to the queue: %s" % e.ti)


func unqueue(id: String) -> void:
	if main.is_host():
		_queue_remove(id)
	else:
		main.send({"t": "jb_qr", "id": id})


func clear_queue() -> void:
	if main.is_host():
		queue.clear()
		_send_queue()
	else:
		main.send({"t": "jb_qc"})


## Plays a queued song now, taking it out of the queue.
func play_queued(id: String) -> void:
	for e: Dictionary in queue:
		if str(e.get("id", "")) == id:
			unqueue(id)
			play_entry(e.duplicate())
			return


func _queue_add(e: Dictionary) -> void:
	if queue.size() >= MAX_QUEUE or e.is_empty():
		return
	queue.append(e)
	_send_queue()
	if not playing:
		_advance(str(current.get("id", "")))


func _queue_remove(id: String) -> void:
	for i in queue.size():
		if str(queue[i].get("id", "")) == id:
			queue.remove_at(i)
			_send_queue()
			return


## The host shares its queue.
func _send_queue() -> void:
	main.send({"t": "jb_q", "q": queue})
	_queue_changed()


func _queue_changed() -> void:
	_prefetch()
	share.prune(_keep_keys())
	_refresh()


## The host moves the room on from the song `ended_id` (if that's still the one on): to the
## queue's first song, else the next bundled one after a bundled song, else another of the same
## player's own songs (their headset picks it).
func _advance(ended_id: String) -> void:
	if ended_id != str(current.get("id", "")):
		return
	if not queue.is_empty():
		var nxt: Dictionary = queue.pop_front()
		_send_queue()
		play_entry(nxt)
		return
	var owner := int(current.get("o", -1))
	if current.is_empty() or int(current.get("b", -1)) >= 0:
		play_entry(bundled_entry((song + 1) % SONGS.size()))
	elif owner == main.me():
		if not _shuffle_mine():
			play_entry(bundled_entry((song + 1) % SONGS.size()))
	elif main.avatars.has(owner):
		main.send({"t": "jb_more", "o": owner})
	else:
		play_entry(bundled_entry((song + 1) % SONGS.size()))


## Sends my songs at the front of the queue to my friends ahead of time, so they start at once.
func _prefetch() -> void:
	if main == null or not main.has_friends():
		return
	for e: Dictionary in queue.slice(0, 2):
		if _is_mine(e) and share.wants(int(e.h)):
			var s: Dictionary = _by_hash.get(int(e.h), {})
			if not s.is_empty():
				share.send(int(e.h), FileAccess.get_file_as_bytes(str(s.p)))


## Friends' songs to keep in memory: the one on now and the next two.
func _keep_keys() -> Array:
	var keys: Array = []
	for e: Dictionary in [current] + queue.slice(0, 2):
		if int(e.get("b", -1)) < 0 and not e.is_empty():
			keys.append(_key(e))
	return keys


## The text of the next n songs in the queue.
func up_next_text(n: int) -> String:
	if queue.is_empty():
		return "Up next: nothing queued. Search songs to add some."
	var lines := PackedStringArray(["Up next:"])
	for i in mini(n, queue.size()):
		lines.append("%d. %s" % [i + 1, _clip(song_name(queue[i]), 44)])
	if queue.size() > n:
		lines.append("+ %d more" % (queue.size() - n))
	return "\n".join(lines)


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
	for c: Node in zone_controls:
		c.refresh()
	_mix()


## Where this headset hears from (null when there's no camera yet).
func ear() -> Variant:
	if main == null or main.camera == null or not (main.camera as Node3D).is_inside_tree():
		return null
	return (main.camera as Node3D).global_position


const MAX_GAIN := 1.4125   # +3 dB: how much louder than its volume a speaker gets close up
const FADE := 0.2          # a speaker fades out over the last fifth of its reach
const CLEAR_HZ := 20000.0  # a speaker right by you: nothing cut
const FAR_HZ := 3500.0     # one at the edge of its reach, in your room (or both outdoors)
const WALL_HZ := 800.0     # one in another room, through the walls...
const WALL_DB := -5.0      # ...and that much quieter
const MUFFLE_EASE := 3.0   # how fast the muffling follows you (1/s)


## The song plays once, on _player, so every speaker is in step (when each speaker had a player
## of its own, one starting as you came into earshot landed a little behind the rest, and they
## echoed). Each frame _player is turned up by the speakers in earshot, each as loud as a player
## of its own would be there (its zone and trim, unit_size / distance, up to +3 dB, fading out at
## its reach), and set toward them, weighted by how loud each is; with speakers all round, it
## pans less. And muffled: a speaker in your room a little more the further it is (CLEAR_HZ to
## FAR_HZ across its reach), one in another room a lot (WALL_HZ, and WALL_DB quieter); the Music
## bus's low-pass takes their loudness-weighted mix (in log Hz), eased (MUFFLE_EASE), so leaving
## a room closes it in and walking up to new speakers opens it out. delta 0: no easing.
func _mix(delta := 0.0) -> void:
	_heard.fill(0)
	if not _player.playing:
		return
	var e: Variant = ear()
	if e == null:
		_player.volume_db = zone_db(LOUNGE)
		return
	var here := _room_of(e as Vector3, true)
	var power := 0.0
	var toward := Vector3.ZERO
	var muffle := 0.0
	for k in _speakers.size():
		var s: Array = _speakers[k]
		var g := _gain(s, e)
		if g <= 0.0:
			continue
		_heard[s[1]] += 1
		var at: Vector3 = (s[0] as Node3D).global_position
		var hz := WALL_HZ
		if _speaker_room(k) == here:
			hz = exp(lerpf(log(CLEAR_HZ), log(FAR_HZ), clampf(at.distance_to(e) / float(s[4]), 0.0, 1.0)))
		else:
			g *= db_to_linear(WALL_DB)
		var d: Vector3 = at - (e as Vector3)
		power += g * g
		muffle += g * g * log(hz)
		if d.length_squared() > 1e-4:
			toward += d.normalized() * g * g
	if power < 1e-8:
		_player.volume_db = -80.0
		return
	var target := muffle / power
	_muffle = target if delta <= 0.0 else lerpf(_muffle, target, 1.0 - exp(-MUFFLE_EASE * delta))
	if _lowpass:
		_lowpass.cutoff_hz = exp(_muffle)
	_player.volume_db = linear_to_db(sqrt(power))
	var m := toward / power   # the loudness-weighted mean direction, at most 1 long
	_player.panning_strength = clampf(m.length(), 0.0, 1.0)
	_player.global_position = (e as Vector3) + (m.normalized() if m.length_squared() > 1e-6 else Vector3.FORWARD) * 2.0


## The muffling's cutoff now, in Hz (the test reads it).
func muffle_hz() -> float:
	return exp(_muffle)


## The room a point is in (room_cull's index, -1 outdoors; everywhere's one room without it).
func _room_of(p: Vector3, eye := false) -> int:
	var rc: Node = main.get("room_cull") if main else null
	if rc == null:
		return -1
	return rc._room_index(Vector2(p.x, p.z), eye and p.y > RoomCull.UP_EYE)


## Speaker k's room, found once room_cull is up (they don't move).
func _speaker_room(k: int) -> int:
	if main == null or main.get("room_cull") == null:
		return -1
	while _speaker_rooms.size() < _speakers.size():
		_speaker_rooms.append(_room_of((_speakers[_speaker_rooms.size()][0] as Node3D).global_position))
	return _speaker_rooms[k]


## How loud (linear) a speaker [node, zone, trim, unit, reach] is at e.
func _gain(s: Array, e: Vector3) -> float:
	var zdb := zone_db(s[1])
	if zdb <= -79.0:
		return 0.0
	var reach: float = s[4]
	var d := (s[0] as Node3D).global_position.distance_to(e)
	if d >= reach:
		return 0.0
	var g := db_to_linear(zdb + float(s[2])) * minf(float(s[3]) / maxf(d, 0.01), MAX_GAIN)
	return g * clampf((reach - d) / (reach * FADE), 0.0, 1.0)


## The speakers in a zone you'd hear now (the test reads it).
func speakers_heard(z: int) -> int:
	return _heard[z]


func speaker_count(z: int) -> int:
	var n := 0
	for s: Array in _speakers:
		if s[1] == z:
			n += 1
	return n


## Puts `e` on here (no message): plays it from `from_s` seconds in, or stops (on = false). The
## song already on isn't restarted (the full state sent to a joiner reaches everyone).
func _apply_now(e: Dictionary, on: bool, from_s := 0.0) -> void:
	var same := not e.is_empty() and str(e.get("id", "")) == str(current.get("id", ""))
	if on and same and playing and (_wait != "" or _player.playing):
		_refresh()
		return
	current = e
	playing = on and not e.is_empty()
	_start_ms = Time.get_ticks_msec() - int(from_s * 1000.0)
	_wait = ""
	if not playing:
		_stop_all()
		_refresh()
		return
	var b := int(e.get("b", -1))
	if b >= 0:
		song = clampi(b, 0, SONGS.size() - 1)
		_cur_bytes = PackedByteArray()
		_play_all(_stream(song), from_s)
		art.show_song(str(e.get("ti", "")), str(e.get("ar", "")))
	elif _is_mine(e):
		_play_mine(from_s)
	else:
		_play_friends(from_s)
	share.prune(_keep_keys())
	_refresh()


func _is_mine(e: Dictionary) -> bool:
	return not e.is_empty() and int(e.get("b", -1)) < 0 and main != null and int(e.get("o", -1)) == main.me()


## A friend's song's key in song_share.
func _key(e: Dictionary) -> String:
	return SongShare.key_of(int(e.get("o", -1)), int(e.get("h", 0)))


static func _mp3(bytes: PackedByteArray) -> AudioStreamMP3:
	var s := AudioStreamMP3.new()
	s.data = bytes
	return s


## One of my songs: read from storage, play it and send it to my friends.
func _play_mine(from_s: float) -> void:
	var s: Dictionary = _by_hash.get(int(current.get("h", 0)), {})
	var bytes := FileAccess.get_file_as_bytes(str(s.p)) if not s.is_empty() else PackedByteArray()
	if bytes.is_empty():
		if not _ask_all_files():
			main.notify("Couldn't read %s" % song_name(current))
		_cur_bytes = PackedByteArray()
		_stop_all()
		_fails += 1
		if _fails < 3:
			_song_over.call_deferred()
		return
	_fails = 0
	_cur_bytes = bytes
	_play_all(_mp3(bytes), from_s)
	art.show_song(str(current.ti), str(current.ar), bytes)
	share.send(int(current.h), bytes, true)


## A friend's song: play it if it's here, else wait for it (or, too big to send, show it).
func _play_friends(_from_s: float) -> void:
	var key := _key(current)
	_cur_bytes = PackedByteArray()
	if int(current.get("n", 0)) > SongShare.MAX_SHARE:
		_wait = "too big"
		_stop_all()
		art.show_song(str(current.get("ti", "")), str(current.get("ar", "")))
	elif share.has_song(key):
		_start_friends(key)
	else:
		_wait = "loading"
		_asked_ms = Time.get_ticks_msec()
		_stop_all()
		art.clear()


## A friend's song has arrived: join it where it's got to.
func _start_friends(key: String) -> void:
	var bytes := share.get_song(key)
	var s := _mp3(bytes)
	var at := maxf((Time.get_ticks_msec() - _start_ms) / 1000.0, 0.0)
	_wait = ""
	_cur_bytes = bytes
	art.show_song(str(current.get("ti", "")), str(current.get("ar", "")), bytes)
	if at < s.get_length() - 0.5:
		_play_all(s, at)
	else:
		_stop_all()


func _on_song_ready(key: String) -> void:
	if playing and _wait == "loading" and key == _key(current):
		_start_friends(key)
		_refresh()
	share.prune(_keep_keys())


## Asks the song's owner to send it (again).
func _ask() -> void:
	_asked_ms = Time.get_ticks_msec()
	main.send({"t": "jb_need", "o": int(current.get("o", -1)), "h": int(current.get("h", 0))})


## A friend asked for one of my songs.
func _resend(h: int) -> void:
	var bytes := _cur_bytes if _is_mine(current) and int(current.h) == h else PackedByteArray()
	if bytes.is_empty() and _by_hash.has(h):
		bytes = FileAccess.get_file_as_bytes(str(_by_hash[h].p))
	share.send(h, bytes, true, true)


func _play_all(stream: AudioStream, from_s := 0.0) -> void:
	_now_stream = stream
	_player.stream = stream
	_player.play(from_s)
	_mix()


func _stop_all() -> void:
	_now_stream = null
	_player.stop()
	_heard.fill(0)


func _on_finished() -> void:
	if playing:
		_song_over()


## The song on now has ended here. The host moves everyone on; the owner of an own song tells
## the host when it has ended (the host may not have it).
func _song_over() -> void:
	if not playing:
		return
	var id := str(current.get("id", ""))
	if main.is_host():
		_advance(id)
	elif _is_mine(current):
		main.send({"t": "jb_end", "id": id})


# ---------------------------------------------------------------- my own music

## Looks for MP3s in the Quest's Music folder (Android asks once for permission).
func _scan_local() -> void:
	if OS.get_name() == "Android":
		var perm := "android.permission.READ_MEDIA_AUDIO"
		if not perm in OS.get_granted_permissions() and not "android.permission.READ_EXTERNAL_STORAGE" in OS.get_granted_permissions():
			get_tree().on_request_permissions_result.connect(func(p: String, granted: bool) -> void:
				if granted and (p.ends_with("READ_MEDIA_AUDIO") or p.ends_with("READ_EXTERNAL_STORAGE")):
					rescan())
			OS.request_permission(perm)
			return
	rescan()


## Android lets the app list the Music folder with READ_MEDIA_AUDIO, but Godot opens files by
## path, which needs "All files access" (MANAGE_EXTERNAL_STORAGE; deploy.ps1 and push-music.ps1
## grant it over adb). Without it, asks once (Android opens its settings page for it) and scans
## again when it's allowed. True if it asked.
func _ask_all_files() -> bool:
	if OS.get_name() != "Android" or _asked_all_files:
		return false
	_asked_all_files = true
	main.notify("Allow \"All files access\" so your own songs can play")
	get_tree().on_request_permissions_result.connect(func(p: String, granted: bool) -> void:
		if granted and p.ends_with("MANAGE_EXTERNAL_STORAGE"):
			rescan())
	OS.request_permission("android.permission.MANAGE_EXTERNAL_STORAGE")
	return true


## Lists my songs again, on a worker thread (the library updates when it's done).
func rescan() -> void:
	if scanning:
		return
	scanning = true
	var dirs := music_dirs.duplicate()
	if dirs.is_empty():
		dirs = [OS.get_system_dir(OS.SYSTEM_DIR_MUSIC), OS.get_user_data_dir() + "/music"]
	_scan_task = WorkerThreadPool.add_task(func() -> void: _scanned.call_deferred(MusicLibrary.scan(dirs)))


func _scanned(songs: Array) -> void:
	scanning = false
	if _scan_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_scan_task)
		_scan_task = -1
	library = songs
	_by_hash.clear()
	for s: Dictionary in library:
		_by_hash[int(s.h)] = s
	var unread := library.filter(func(s: Dictionary) -> bool: return int(s.n) <= 0).size()
	print("Jukebox: %d songs in my music (%d unreadable)" % [library.size(), unread])
	if unread > 0:
		_ask_all_files()
	_refresh()
	if main and main.get("menu") != null:
		main.menu.library_changed()


## Shuffle: one of my songs at random (not one of the last few), for everyone.
func _on_my_music() -> void:
	if library.is_empty():
		if scanning:
			main.notify("Still looking through your music...")
		else:
			main.notify("Copy MP3s into the Quest's Music folder to play your own songs here")
			rescan()
		return
	_shuffle_mine()


func _shuffle_mine() -> bool:
	if library.is_empty():
		return false
	var pick: Dictionary = library[randi() % library.size()]
	for i in 10:
		if not int(pick.h) in _played:
			break
		pick = library[randi() % library.size()]
	_played.append(int(pick.h))
	while _played.size() > mini(50, library.size() / 2):
		_played.pop_front()
	play_entry(own_entry(pick))
	return true


## Songs matching every word of `query` in their title, artist or album (everything for ""):
## mine and the jukebox's, sorted by artist, album and title ("k"). Mine are library entries (they
## have p); the jukebox's are {b, ti, ar, al, k}.
func search(query: String) -> Array:
	var words := query.to_lower().split(" ", false)
	var out: Array = []
	for s: Dictionary in library:
		if _matches(str(s.s), words):
			out.append(s)
	# The jukebox's own go in among them in the same order (by artist, album, title; the
	# Songs page's A-Z jumps by it), so the library's sort holds.
	for i in SONGS.size():
		var r := {"b": i, "ti": SONGS[i][1], "ar": BUNDLED_ARTIST, "al": SONGS[i][2]}
		r.k = ("%s	%s	%s" % [r.ar, r.al, r.ti]).to_lower()
		if _matches(("%s %s %s" % [r.ti, r.ar, r.al]).to_lower(), words):
			out.insert(out.bsearch_custom(r, func(a: Dictionary, b: Dictionary) -> bool: return str(a.k) < str(b.k)), r)
	return out


## Where in search() results (sorted by "k") the first song filed under letter starts ("#":
## the top, before the letters).
static func letter_start(results: Array, letter: String) -> int:
	if letter == "#":
		return 0
	return results.bsearch_custom(letter.to_lower(), func(r: Variant, l: Variant) -> bool:
		return str(r.k if r is Dictionary else r) < str(l.k if l is Dictionary else l))


static func _matches(text: String, words: PackedStringArray) -> bool:
	for w in words:
		if not text.contains(w):
			return false
	return true


# ---------------------------------------------------------------- display

static func _clip(t: String, n: int) -> String:
	return t if t.length() <= n else t.left(n - 3).strip_edges() + "..."


## "Artist - Title" (or just the title).
static func song_name(e: Dictionary) -> String:
	var ar := str(e.get("ar", ""))
	var ti := str(e.get("ti", ""))
	return ti if ar == "" else "%s - %s" % [ar, ti]


## What's playing, in words (the jukebox, the stand speakers and the menu show it).
func status_text() -> String:
	if current.is_empty() or not playing:
		return "Pick a song"
	var b := int(current.get("b", -1))
	if b >= 0:
		return "Now playing:  %s  (%s)" % [SONGS[b][1], SONGS[b][2]]
	var t := song_name(current)
	if _is_mine(current):
		return "My music:  %s" % t
	return "%s's music:  %s" % [main.name_of(int(current.get("o", -1))), t]


## Where the song on now comes from, and whether everyone can hear it.
func source_text() -> String:
	if current.is_empty() or not playing or int(current.get("b", -1)) >= 0:
		return ""
	if _is_mine(current):
		if not main.has_friends():
			return "From your music"
		if int(current.get("n", 0)) > SongShare.MAX_SHARE:
			return "From your music: too big to send, only you can hear it"
		return "From your music, playing for everyone"
	var who: String = main.name_of(int(current.get("o", -1)))
	match _wait:
		"loading":
			return "Coming from %s's headset... %d%%" % [who, roundi(100.0 * share.progress(_key(current)))]
		"too big":
			return "%s's song is too big to send: only they can hear it" % who
	return "From %s's music" % who


func _refresh() -> void:
	var text := status_text()
	_label.text = text
	_play_button.set_text("Stop" if playing else "Play")
	var b := int(current.get("b", -1))
	for i in _song_buttons.size():
		_song_buttons[i].active = playing and b == i
	for l: Array in _speaker_labels:
		(l[0] as Label3D).text = text if playing else str(l[1])
	if _board_title:
		var on := playing and not current.is_empty()
		_board_title.text = _clip(str(current.get("ti", "")), 40) if on else "Nothing playing"
		var al := str(current.get("al", ""))
		_board_artist.text = (str(current.get("ar", "")) + ("  ·  " + al if al != "" else "")) if on else "Pick a song on the jukebox, or search"
		_board_status.text = source_text()
		_board_next.text = up_next_text(3)
	if main and main.get("menu") != null:
		main.menu.refresh_music()


func _exit_tree() -> void:
	if _scan_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_scan_task)
		_scan_task = -1


func _process(delta: float) -> void:
	_t += delta
	_mix(delta)
	_gate -= delta
	if _gate <= 0.0:
		_gate = 0.25
		if playing and _wait == "loading":
			if not share.receiving(_key(current)) and Time.get_ticks_msec() - _asked_ms > 2500:
				_ask()
			_refresh()
	var on := 1.0 if _now_stream != null and _player.playing else 0.0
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


## A point the music is heard from (_mix): unit, the distance where it's at its zone's volume
## (louder nearer, quieter further); reach, how far it carries.
func _add_source(p: Node3D, pos: Vector3, zone: int, trim: float, unit: float, reach: float) -> void:
	var n := Node3D.new()
	n.position = pos
	p.add_child(n)
	_speakers.append([n, zone, trim, unit, reach])


## One mesh per material for a speaker's static parts (the Quest is draw-call bound); its
## buttons and zone controls light up and move, so they stay as they are.
func _merge(p: Node3D) -> void:
	var skip: Array = []
	for n: Node in p.find_children("*", "", true, false):
		if n.has_method("press") or n is ZoneControl:
			skip.append(n)
	Kit.merge_static(p, skip, func(_q: Vector3) -> String: return "")


## The materials every speaker's drivers share (made once, so each speaker merges to a few
## draw calls): the cones, rubber (surrounds, baskets, feet, cables, ports), and metal (frame
## rings, tweeter domes, badges, stands).
var _cone_m: StandardMaterial3D
var _rubber_m: StandardMaterial3D
var _metal_m: StandardMaterial3D


func _driver_mats() -> void:
	if _cone_m == null:
		_cone_m = Kit.mat(Color(0.13, 0.13, 0.14), 0.8)
		_rubber_m = Kit.mat(Color(0.035, 0.035, 0.04), 0.85)
		_metal_m = Kit.mat(Color(0.72, 0.73, 0.76), 0.3, 0.85)


## A surface of revolution round z: profile points (radius, z), from the outside in; its front
## faces the side profile's normal (dz, -dr) points to (toward +z for a disc).
static func _dish(profile: PackedVector2Array, sides := 28) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := profile.size()
	for k in n:
		var t: Vector2 = profile[mini(k + 1, n - 1)] - profile[maxi(k - 1, 0)]
		var nrm := Vector2(t.y, -t.x).normalized()
		for j in sides + 1:
			var a := TAU * j / sides
			var c := Vector2(cos(a), sin(a))
			st.set_normal(Vector3(c.x * nrm.x, c.y * nrm.x, nrm.y))
			st.set_uv(Vector2(float(j) / sides, float(k) / maxf(n - 1, 1)))
			st.add_vertex(Vector3(c.x * profile[k].x, c.y * profile[k].x, profile[k].y))
	var row := sides + 1
	for k in n - 1:
		for j in sides:
			var a0 := k * row + j
			var b0 := a0 + 1
			var c0 := a0 + row + 1
			var d0 := a0 + row
			# Clockwise from the front (Godot's front faces).
			st.add_index(a0)
			st.add_index(c0)
			st.add_index(b0)
			st.add_index(a0)
			st.add_index(d0)
			st.add_index(c0)
	return st.commit()


func _part(parent: Node3D, mesh: Mesh, at: Transform3D, m: Material) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = m
	mi.layers = Kit.vis_layers
	mi.transform = at
	parent.add_child(mi)


## A woofer of radius r on a face, its middle at `at` (its +z out of the face): a basket rim
## standing out from the face, a metal frame ring, a rolled rubber surround, a shallow cone and a
## domed dust cap. It stands proud of the face by about r / 4 (a cone sunk into a solid cabinet
## wouldn't show).
func _woofer(parent: Node3D, at: Transform3D, r: float) -> void:
	_driver_mats()
	var depth := r * 0.24
	var front := depth + 0.004
	_part(parent, _dish(PackedVector2Array([Vector2(r + 0.012, 0.001), Vector2(r + 0.012, front)]), 28), at, _rubber_m)
	_part(parent, _dish(PackedVector2Array([Vector2(r + 0.013, front), Vector2(r + 0.012, front + 0.003),
		Vector2(r + 0.002, front + 0.003), Vector2(r, front + 0.001)])), at, _metal_m)
	var roll := PackedVector2Array()
	var rr := 0.009
	for k in 7:
		var a := PI * k / 6.0
		roll.append(Vector2(r - rr + rr * cos(a), front - 0.002 + rr * 0.8 * sin(a)))
	_part(parent, _dish(roll), at, _rubber_m)
	var lip := r - 2.0 * rr
	_part(parent, _dish(PackedVector2Array([Vector2(lip, front - 0.002), Vector2(lerpf(lip, r * 0.32, 0.55), front - 0.002 - depth * 0.62),
		Vector2(r * 0.32, front - 0.002 - depth)])), at, _cone_m)
	var cap := PackedVector2Array()
	var cr := r * 0.33
	for k in 6:
		var a := PI / 2.0 * k / 5.0
		cap.append(Vector2(cr * cos(a), front - 0.002 - depth + cr * 0.45 * sin(a)))
	_part(parent, _dish(cap), at, _rubber_m)


## A dome tweeter of radius r on a face (as _woofer): a black faceplate and a metal dome.
func _tweeter(parent: Node3D, at: Transform3D, r: float) -> void:
	_driver_mats()
	_part(parent, _dish(PackedVector2Array([Vector2(r + 0.014, 0.001), Vector2(r + 0.014, 0.004), Vector2(r + 0.012, 0.006),
		Vector2(r + 0.002, 0.006), Vector2(r, 0.004)]), 24), at, _rubber_m)
	var dome := PackedVector2Array()
	for k in 6:
		var a := PI / 2.0 * k / 5.0
		dome.append(Vector2(r * cos(a), 0.004 + r * 0.6 * sin(a)))
	_part(parent, _dish(dome, 24), at, _metal_m)


## A cabinet's front: a woofer low and a tweeter above it, on the face at z = face of a w x h
## cabinet whose bottom is at y = 0 (in parent's space).
func _drivers(parent: Node3D, w: float, h: float, face: float) -> void:
	var r := minf(w * 0.36, h * 0.27)
	_woofer(parent, Transform3D(Basis.IDENTITY, Vector3(0, h * 0.37, face)), r)
	_tweeter(parent, Transform3D(Basis.IDENTITY, Vector3(0, h * 0.37 + r + 0.075, face)), 0.019)


## A row of Prev / Play-Stop / Next buttons, `width` wide, its middle at pos, under parent (a
## speaker's controls; under a pop-up ZoneControl they show and hide with it).
func _transport(parent: Node3D, pos: Vector3, width: float, h: float) -> void:
	var gap := 0.008
	var bw := (width - 2.0 * gap) / 3.0
	var row := [["Prev", Color(0.3, 0.3, 0.5), _on_prev], ["Play / Stop", Color(0.2, 0.5, 0.3), _on_play],
		["Next", Color(0.3, 0.3, 0.5), _on_next]]
	for i in 3:
		var b := Button3D.new(row[i][0], Vector2(bw, h), row[i][1], row[i][2])
		b.position = pos + Vector3((i - 1) * (bw + gap), 0, 0)
		parent.add_child(b)


## A speaker on a stand (the patio's, by the back door) that plays whatever the jukebox plays,
## with Prev / Play / Next buttons, its zone's volume and a now-playing label. pos/yaw in world space,
## +z of the speaker faces its listeners.
func add_speaker(pos: Vector3, yaw: float, zone := PATIO) -> void:
	_driver_mats()
	var p := _mount(pos, yaw)
	var black := Kit.mat(Color(0.06, 0.06, 0.07), 0.6)
	var before := Kit.vis_layers
	Kit.vis_layers = Kit.VIS_OUTDOOR
	for i in 3:
		var a := TAU * i / 3.0
		var foot := Vector3(sin(a) * 0.38, 0.0, cos(a) * 0.38)
		var leg := MeshInstance3D.new()
		leg.mesh = Kit.tube_mesh([PackedVector3Array([foot, Vector3(0, 0.55, 0)])], 0.012, 6)
		leg.material_override = _metal_m
		leg.layers = Kit.vis_layers
		p.add_child(leg)
	Kit.add_cylinder(p, 0.018, 0.75, Vector3(0, 0.82, 0), _metal_m, 0, -1.0, 8)
	var cab := Node3D.new()
	cab.position = Vector3(0, 1.17, 0)
	p.add_child(cab)
	Kit.add_rbox(cab, Vector3(0.36, 0.56, 0.3), Vector3(0, 0.28, 0), black, 0.03, Kit.LAYER_FURNITURE)
	_drivers(cab, 0.36, 0.56, 0.15)
	# A bass port low on the front.
	Kit.add_rbox(cab, Vector3(0.14, 0.024, 0.006), Vector3(0, 0.045, 0.1515), _rubber_m, 0.01)
	Kit.vis_layers = before
	_add_source(p, Vector3(0, 1.45, 0.15), zone, 1.0, 6.0, 45.0)
	var zc := ZoneControl.new(self, zone, 0.42, 0.05)
	zc.position = Vector3(0, 0.995, 0.04)
	zc.rotation.x = -0.5
	p.add_child(zc)
	# Under the volume row, where the panel's lean puts it in front of the pole (above, the pole
	# went through the middle button).
	_transport(zc, Vector3(0, -0.07, 0), 0.5, 0.06)
	_speaker_labels.append([Kit.add_label(p, "", 0.035, Vector3(0, 1.8, 0.0), 0.0, Color(1, 0.9, 0.6)),
		"%s speaker" % ZoneControl.ZONES[zone]])
	_merge(p)
	_refresh()


## An all-weather speaker sitting on the ground (the yard's), tilted back a little toward its
## listeners, in a dark green that sinks into the hedges: a rounded cabinet on rubber feet, a
## woofer and a tweeter, a bass port, a small badge and its cable into the ground. Its zone's
## volume pops up over it while you're within `near` m. pos: the ground under its middle; yaw
## turns its +z front toward the listeners.
func add_ground_speaker(pos: Vector3, yaw: float, zone := YARD, near := 1.5) -> void:
	_driver_mats()
	var p := _mount(pos, yaw)
	var shell := Kit.mat(Color("27301f"), 0.6)
	var before := Kit.vis_layers
	Kit.vis_layers = Kit.VIS_OUTDOOR
	var w := 0.3
	var h := 0.46
	var d := 0.24
	var tilt := 0.14   # 8 degrees back
	var foot := 0.012
	var lift := foot + d * sin(tilt)   # the front edge, raised by the tilt
	# Rubber feet: two at the back, a bar along the front (each 2 mm up into the cabinet).
	for sx: float in [-1.0, 1.0]:
		Kit.add_box(p, Vector3(0.04, foot + 0.002, 0.03), Vector3(sx * (w / 2.0 - 0.04), (foot + 0.002) / 2.0, -d / 2.0 + 0.02), _rubber_m)
	Kit.add_box(p, Vector3(w - 0.05, lift + 0.002, 0.03), Vector3(0, (lift + 0.002) / 2.0, d / 2.0 - 0.025), _rubber_m)
	# The cabinet, turned back about its back-bottom edge (cab's origin).
	var cab := Node3D.new()
	cab.position = Vector3(0, foot, -d / 2.0)
	cab.rotation.x = -tilt
	p.add_child(cab)
	Kit.add_rbox(cab, Vector3(w, h, d), Vector3(0, h / 2.0, d / 2.0), shell, 0.035, Kit.LAYER_FURNITURE)
	var drv := Node3D.new()
	drv.position = Vector3(0, 0.02, 0)
	cab.add_child(drv)
	_drivers(drv, w, h, d)
	Kit.add_rbox(cab, Vector3(w * 0.45, 0.02, 0.006), Vector3(0, 0.035, d + 0.001), _rubber_m, 0.008)
	Kit.add_box(cab, Vector3(0.05, 0.011, 0.003), Vector3(0, h - 0.035, d + 0.0015), _metal_m)
	Kit.vis_layers = before
	# The cable from a terminal on its back, down and into the ground behind.
	var cable := MeshInstance3D.new()
	cable.mesh = Kit.tube_mesh([PackedVector3Array([Vector3(0.06, 0.09, -d / 2.0 + 0.006), Vector3(0.07, 0.05, -d / 2.0 - 0.06),
		Vector3(0.08, 0.008, -d / 2.0 - 0.14), Vector3(0.09, -0.03, -d / 2.0 - 0.24)])], 0.004, 6)
	cable.material_override = _rubber_m
	cable.layers = Kit.VIS_OUTDOOR
	p.add_child(cable)
	_add_source(p, Vector3(0, foot + h / 2.0, d / 2.0), zone, 1.0, 6.0, 45.0)
	_merge(p)
	# Its zone's volume, over it while you're near.
	var zc := ZoneControl.new(self, zone, 0.42, 0.05)
	zc.near = near
	zc.position = Vector3(0, 0.95, 0.1)
	_transport(zc, Vector3(0, 0.065, 0), 0.42, 0.05)
	p.add_child(zc)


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
	_add_source(p, Vector3(0, mid_y, D / 2.0), zone, -3.0, 2.5, 16.0)
	_merge(p)


## Speakers set into a ceiling (the games room's, the secret room's), all under one root so a
## room's merge to one draw call per material: a trim ring painted to match the ceiling and a
## coaxial driver, a woofer with a tweeter on a bridge in its middle, only a centimetre or so
## proud. ats: the middles of them, on the ceiling. vis: the room's layer; trim: the ring's colour
## (the default, a dark grey, shows on the games room's near-black ceiling); unit/reach: as
## _add_source.
func add_ceiling_speakers(ats: Array, zone := GAMES, vis := Kit.VIS_INDOOR, trim := Color(0.24, 0.24, 0.27),
		unit := 4.0, reach := 20.0) -> void:
	_driver_mats()
	var first: Vector3 = ats[0]
	var p := _mount(first, 0.0)
	var before := Kit.vis_layers
	Kit.vis_layers = vis
	var ring := Kit.mat(trim, 0.6)
	# Facing down: the dish's +z turned to -y.
	var down := Basis(Vector3.RIGHT, PI / 2.0)
	var trim_mesh := _dish(PackedVector2Array([Vector2(0.14, 0.002), Vector2(0.138, 0.005), Vector2(0.126, 0.007),
		Vector2(0.104, 0.007), Vector2(0.1, 0.005)]), 36)
	for at: Vector3 in ats:
		var l := at - first
		_part(p, trim_mesh, Transform3D(down, l), ring)
		# The woofer, shallow, its frame inside the trim ring.
		var wf := Node3D.new()
		wf.transform = Transform3D(down, l + Vector3(0, -0.004, 0))
		p.add_child(wf)
		_shallow_woofer(wf, 0.1)
		_tweeter(wf, Transform3D(Basis.IDENTITY, Vector3(0, 0, 0.004)), 0.02)
		_add_source(p, l + Vector3(0, -0.1, 0), zone, 0.0, unit, reach)
	Kit.vis_layers = before
	_merge(p)


## A flat woofer for a ceiling (a rolled surround and a cone only ~1 cm deep), at the node's
## origin facing its +z.
func _shallow_woofer(parent: Node3D, r: float) -> void:
	var roll := PackedVector2Array()
	var rr := 0.008
	for k in 7:
		var a := PI * k / 6.0
		roll.append(Vector2(r - rr + rr * cos(a), 0.004 + rr * 0.7 * sin(a)))
	_part(parent, _dish(roll, 32), Transform3D.IDENTITY, _rubber_m)
	_part(parent, _dish(PackedVector2Array([Vector2(r - 2.0 * rr, 0.004), Vector2(0.036, 0.0)]), 32), Transform3D.IDENTITY, _cone_m)


## A volume plate on a wall for a zone you can't reach (the games room's ceiling speakers).
## pos: on the wall's face, yaw turns its front out of the wall.
func add_zone_plate(pos: Vector3, yaw: float, zone: int, title: String) -> void:
	var p := _mount(pos, yaw)
	var before := Kit.vis_layers
	Kit.vis_layers = Kit.VIS_INDOOR
	Kit.add_rbox(p, Vector3(0.62, 0.28, 0.02), Vector3(0, -0.04, 0.012), Kit.mat(Color(0.1, 0.1, 0.13), 0.3, 0.3), 0.01)
	Kit.vis_layers = before
	Kit.add_label(p, title, 0.032, Vector3(0, 0.052, 0.025), 0.0, Color(0.3, 0.95, 1.0))
	var zc := ZoneControl.new(self, zone, 0.58, 0.06, false)
	zc.position = Vector3(0, -0.03, 0.03)
	p.add_child(zc)
	_transport(zc, Vector3(0, -0.08, 0), 0.58, 0.06)


## A zone's controls floating in the room, shown while you're within `near` metres of them
## (over the lounge's mantel speakers, which are too small to carry their own).
func add_zone_popup(pos: Vector3, yaw: float, zone: int, near := 1.6) -> void:
	var p := _mount(pos, yaw)
	var zc := ZoneControl.new(self, zone, 0.44, 0.05)
	zc.near = near
	_transport(zc, Vector3(0, 0.065, 0), 0.44, 0.05)
	p.add_child(zc)


# ---------------------------------------------------------------- network

func handle(msg: Dictionary, _from: int) -> void:
	match str(msg.get("t", "")):
		"jb_now":
			_apply_now(_dict(msg.get("e")), bool(msg.get("on", false)))
		"jb_full":
			queue = _list(msg.get("q"))
			_apply_now(_dict(msg.get("e")), bool(msg.get("on", false)), float(msg.get("pos", 0.0)))
			if _wait == "loading":
				_asked_ms = 0   # a joiner: the owner didn't send it to us, ask now
			var zv: Array = msg.get("zv", [])
			var zm: Array = msg.get("zm", [])
			for z in mini(zv.size(), zm.size()):
				set_zone(z, int(zv[z]), bool(zm[z]))
			_queue_changed()
		"jb_z":
			set_zone(int(msg.get("z", -1)), int(msg.get("v", ZONE_START)), bool(msg.get("m", false)))
		"jb_q":
			queue = _list(msg.get("q"))
			_queue_changed()
		"jb_qa":
			if main.is_host():
				_queue_add(_dict(msg.get("e")))
		"jb_qr":
			if main.is_host():
				_queue_remove(str(msg.get("id", "")))
		"jb_qc":
			if main.is_host():
				queue.clear()
				_send_queue()
		"jb_skip", "jb_end":
			if main.is_host():
				_advance(str(msg.get("id", "")))
		"jb_more":
			if int(msg.get("o", -1)) == main.me() and not _shuffle_mine():
				_on_song((song + 1) % SONGS.size())
		"jb_need":
			if int(msg.get("o", -1)) == main.me():
				_resend(int(msg.get("h", 0)))


static func _dict(v: Variant) -> Dictionary:
	return v if v is Dictionary else {}


static func _list(v: Variant) -> Array:
	var out: Array = []
	if v is Array:
		for e: Variant in v:
			if e is Dictionary:
				out.append(e)
	return out


func full_state() -> Dictionary:
	var pos := 0.0
	if playing:
		if _player.playing:
			pos = _player.get_playback_position() + AudioServer.get_time_since_last_mix()
		else:
			pos = (Time.get_ticks_msec() - _start_ms) / 1000.0
	return {"t": "jb_full", "e": current, "on": playing, "pos": snappedf(pos, 0.01), "q": queue,
		"zv": zone_level.duplicate(), "zm": zone_muted.duplicate()}


## My slot changed (joined or left a room): my songs keep up with it, friends' songs go.
func on_identity_changed(old_id: int, new_id: int) -> void:
	share.reset()
	queue = queue.filter(func(e: Dictionary) -> bool: return int(e.get("b", -1)) >= 0 or int(e.get("o", -1)) == old_id)
	for e: Dictionary in queue:
		if int(e.get("b", -1)) < 0:
			e["o"] = new_id
	if not current.is_empty() and int(current.get("b", -1)) < 0:
		if int(current.get("o", -1)) == old_id:
			current["o"] = new_id
		elif playing:
			_apply_now(current, false)
	_refresh()


## A friend left: their songs come out of the queue, and if theirs was on, the host moves on.
func on_peer_left(slot: int) -> void:
	share.forget_slot(slot)
	if not main.is_host():
		return
	var n := queue.size()
	queue = queue.filter(func(e: Dictionary) -> bool: return int(e.get("b", -1)) >= 0 or int(e.get("o", -1)) != slot)
	if queue.size() != n:
		_send_queue()
	if playing and int(current.get("b", -1)) < 0 and int(current.get("o", -1)) == slot:
		_advance(str(current.get("id", "")))
