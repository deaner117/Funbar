extends Node3D
## The floating menu (Y or the menu button opens/closes it; it appears in front of you).
## Pages: Home (room code + join/leave + who's here), Travel, Me (name + colour), Music (the
## jukebox's song and each speaker zone's volume, from anywhere), Settings, Debug (the
## performance monitor and switches that turn costly things off on this headset: debug.gd), Tune
## (sliders for the numbers scripts offer up with main.tune.add: tune.gd).

const Kit := preload("res://src/core/kit.gd")
const Button3D := preload("res://src/ui/button3d.gd")
const ZoneControl := preload("res://src/ui/zone_control.gd")
const Jukebox := preload("res://src/hangout/jukebox.gd")
const Debug := preload("res://src/debug/debug.gd")
const Slider3D := preload("res://src/ui/slider3d.gd")
const Tune := preload("res://src/debug/tune.gd")

const W := 0.84
const H := 0.62
const TAB := Color(0.18, 0.22, 0.3)
const KEY := Color(0.24, 0.28, 0.36)
const GO := Color(0.16, 0.55, 0.32)
const STOP := Color(0.62, 0.22, 0.22)
## The tab buttons' row (its bottom edge is 2.5 cm higher than TOP) and their width.
const TAB_Y := H / 2 - 0.1
const TAB_W := 0.112
## Where a page's content may start: just under the tabs.
const TOP := TAB_Y - 0.05
## The grab bar under the panel (Grip).
const GRIP_W := 0.3

var main: Node
var _pages := {}
var _tabs := {}
var _page := "Home"
var _code := ""
var _name := ""
# Labels and buttons the refresh updates.
var _status: Label3D
var _code_label: Label3D
var _people: Label3D
var _join: Button3D
var _leave: Button3D
var _name_label: Label3D
var _swatches: Array = []
var _turn_buttons: Array = []
var _hand_move_buttons: Array = []
var _range_grab_buttons: Array = []
var _speed_buttons: Array = []
var _view_buttons: Array = []
var _voice_buttons: Array = []
var _mic_bar: MeshInstance3D
var _mic_label: Label3D
var _friend_button: Button3D
var _where: Label3D
var _now_playing: Label3D
var _song_buttons: Array = []
var _music_play: Button3D
var _perf_buttons: Array = []
var _scale_buttons: Array = []
var _rate_buttons: Array = []   # the Debug page's refresh rates (Debug.REFRESH_RATES)
var _switch_buttons := {}   # debug switch key -> Button3D
var _debug_info: Label3D


func _ready() -> void:
	# Panel background.
	var bg := MeshInstance3D.new()
	bg.mesh = Kit.box_mesh(Vector3(W, H, 0.01))
	# Opaque, so it's drawn before (behind) the alpha-blended text rather than over it.
	bg.material_override = Kit.flat(Color(0.07, 0.08, 0.11))
	bg.position.z = -0.012
	bg.layers = Kit.VIS_ALL
	add_child(bg)
	# The bar under it to grab and move it by, by hand or with the laser (Grip).
	var grip := Grip.new(self, GRIP_W, Color(0.55, 0.58, 0.66))
	grip.mesh = Kit.rbox_mesh(Vector3(GRIP_W, 0.024, 0.016), 0.008)
	grip.position = Vector3(0, -H / 2 - 0.035, 0)
	grip.layers = Kit.VIS_ALL
	add_child(grip)
	Kit.add_label(self, "SAM & DEAN WORLDWIDE", 0.032, Vector3(-W / 2 + 0.17, H / 2 - 0.035, 0), 0.0, Color(0.95, 0.8, 0.45))
	_button(self, "X", Vector2(0.06, 0.05), Vector3(W / 2 - 0.045, H / 2 - 0.04, 0), STOP, close)
	var names := ["Home", "Travel", "Me", "Music", "Settings", "Debug", "Tune"]
	for i in names.size():
		var n: String = names[i]
		_tabs[n] = _button(self, n, Vector2(TAB_W, 0.05), Vector3((i - (names.size() - 1) / 2.0) * (TAB_W + 0.006), TAB_Y, 0), TAB, show_page.bind(n))
		var page := Node3D.new()
		add_child(page)
		_pages[n] = page
	_build_home(_pages["Home"])
	_build_travel(_pages["Travel"])
	_build_me(_pages["Me"])
	_build_music(_pages["Music"])
	_build_settings(_pages["Settings"])
	_build_debug(_pages["Debug"])
	_build_tune(_pages["Tune"])
	show_page("Home")


func _button(parent: Node3D, text: String, size: Vector2, pos: Vector3, color: Color, cb: Callable) -> Button3D:
	var b := Button3D.new(text, size, color, cb)
	b.position = pos
	parent.add_child(b)
	return b


func _text(parent: Node3D, text: String, height: float, pos: Vector3, color := Color.WHITE, width := 0.0) -> Label3D:
	var l := Kit.add_label(parent, text, height, pos, 0.0, color)
	if width > 0.0:
		l.width = width / l.pixel_size
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


func show_page(n: String) -> void:
	_page = n
	for k: String in _pages:
		(_pages[k] as Node3D).visible = k == n
		(_tabs[k] as Button3D).active = k == n
	refresh()


## Opens the menu in front of the head.
func open_at(head: Transform3D) -> void:
	var f := -head.basis.z
	f.y = 0
	if f.length_squared() < 0.001:
		f = Vector3.FORWARD
	f = f.normalized()
	var pos := head.origin + f * 0.65 + Vector3(0, -0.18, 0)
	# -Z points away from the viewer, so the front (+Z, where text reads) faces them.
	global_transform = Transform3D(Basis.looking_at(f, Vector3.UP), pos)
	# Tilt it back a little so it faces the eyes.
	rotate_object_local(Vector3.RIGHT, -0.25)
	_code = main.room_code
	_name = main.player_name
	visible = true
	refresh()


func close() -> void:
	visible = false


# ---------------------------------------------------------------- pages

func _build_home(p: Node3D) -> void:
	_status = _text(p, "", 0.026, Vector3(0, 0.135, 0), Color(0.75, 0.85, 1.0), W - 0.06)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_text(p, "Room code (same code = same mansion):", 0.022, Vector3(-0.2, 0.09, 0), Color(0.7, 0.7, 0.75))
	_code_label = _text(p, "", 0.05, Vector3(-0.2, 0.04, 0), Color(1, 1, 1))
	var keys := ["1", "2", "3", "4", "5", "6", "7", "8", "9", "DEL", "0", "CLR"]
	for i in keys.size():
		var k: String = keys[i]
		var pos := Vector3(-0.31 + (i % 3) * 0.11, -0.03 - (i / 3) * 0.065, 0)
		_button(p, k, Vector2(0.1, 0.055), pos, KEY, _on_key.bind(k))
	_join = _button(p, "Join room", Vector2(0.3, 0.07), Vector3(0.2, 0.03, 0), GO, _on_join)
	_leave = _button(p, "Leave (play solo)", Vector2(0.3, 0.07), Vector3(0.2, -0.05, 0), STOP, _on_leave)
	_people = _text(p, "", 0.026, Vector3(0.2, -0.18, 0), Color(0.9, 0.9, 0.9), 0.34)
	_people.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


func _build_travel(p: Node3D) -> void:
	_text(p, "Go to a room:", 0.026, Vector3(0, 0.15, 0), Color(0.7, 0.7, 0.75))
	var rooms := ["Grand Hall", "Game Room", "Gym", "Lounge", "Patio", "Hot Tub"]
	for i in rooms.size():
		var pos := Vector3(-0.19 + (i % 2) * 0.38, 0.08 - (i / 2) * 0.085, 0)
		_button(p, rooms[i], Vector2(0.34, 0.07), pos, KEY, _on_travel.bind(rooms[i]))
	_friend_button = _button(p, "Go to my friend", Vector2(0.34, 0.07), Vector3(0, -0.175, 0), GO, _on_friend)
	_where = _text(p, "", 0.024, Vector3(0, -0.25, 0), Color(0.85, 0.85, 0.9), W - 0.08)
	_where.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


func _build_me(p: Node3D) -> void:
	_name_label = _text(p, "", 0.04, Vector3(0, 0.15, 0), Color.WHITE)
	var rows := ["QWERTYUIOP", "ASDFGHJKL", "ZXCVBNM"]
	for r in rows.size():
		var row: String = rows[r]
		for i in row.length():
			var x := -0.36 + i * 0.08 + r * 0.03
			_button(p, row[i], Vector2(0.07, 0.055), Vector3(x, 0.08 - r * 0.065, 0), KEY, _on_letter.bind(row[i]))
	_button(p, "DEL", Vector2(0.1, 0.055), Vector3(0.28, -0.05, 0), KEY, _on_letter.bind("DEL"))
	_button(p, "SPACE", Vector2(0.16, 0.055), Vector3(-0.32, -0.05, 0), KEY, _on_letter.bind(" "))
	_text(p, "Colour:", 0.024, Vector3(-0.34, -0.13, 0), Color(0.7, 0.7, 0.75))
	var colors: Array = main.colors
	for i in colors.size():
		var b := _button(p, "", Vector2(0.055, 0.055), Vector3(-0.24 + i * 0.07, -0.13, 0), colors[i], _on_color.bind(i))
		_swatches.append(b)
	_button(p, "Save name", Vector2(0.22, 0.06), Vector3(0.0, -0.22, 0), GO, _on_save_name)


## Now playing, the jukebox's songs, Prev / Play / Next / My music, and the four speaker zones.
func _build_music(p: Node3D) -> void:
	var jb: Node = main.modules.get("jb")
	if jb == null:
		return
	_now_playing = _text(p, "", 0.022, Vector3(0, 0.15, 0), Color(1, 0.85, 0.5), W - 0.06)
	_now_playing.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var songs: Array = Jukebox.SONGS
	var rows := ceili(songs.size() / 2.0)
	for i in songs.size():
		var pos := Vector3(-0.2 + (i / rows) * 0.4, 0.11 - (i % rows) * 0.037, 0)
		var b := _button(p, "%s  ·  %s" % [songs[i][1], songs[i][2]], Vector2(0.39, 0.032), pos, Color(0.4, 0.14, 0.16), jb.pick_song.bind(i))
		_song_buttons.append(b)
	var y := 0.11 - rows * 0.037 - 0.012
	_button(p, "Prev", Vector2(0.19, 0.042), Vector3(-0.3, y, 0), KEY, jb.prev_song)
	_music_play = _button(p, "Play", Vector2(0.19, 0.042), Vector3(-0.1, y, 0), GO, jb.toggle_play)
	_button(p, "Next", Vector2(0.19, 0.042), Vector3(0.1, y, 0), KEY, jb.next_song)
	_button(p, "My music", Vector2(0.19, 0.042), Vector3(0.3, y, 0), Color(0.45, 0.25, 0.5), jb.my_music)
	for z in ZoneControl.ZONES.size():
		var zc := ZoneControl.new(jb, z, 0.4, 0.042)
		zc.position = Vector3(-0.205 + (z % 2) * 0.41, y - 0.055 - (z / 2) * 0.05, 0)
		p.add_child(zc)


func refresh_music() -> void:
	var jb: Node = main.modules.get("jb") if main else null
	if _now_playing == null or jb == null:
		return
	_now_playing.text = jb.status_text()
	var on: bool = jb.playing or jb.local_index >= 0
	for i in _song_buttons.size():
		(_song_buttons[i] as Button3D).active = jb.playing and jb.local_index < 0 and jb.remote_local == "" and i == jb.song
	_music_play.set_text("Stop" if on else "Play")


func _build_settings(p: Node3D) -> void:
	var rows := [
		["Turning", ["Snap", "Smooth"], _turn_buttons, _on_turn],
		["Walk speed", ["Slow", "Normal", "Fast"], _speed_buttons, _on_speed],
		["Surroundings", ["Mansion", "My room"], _view_buttons, _on_view],
		["Voice chat", ["Mic on", "Muted"], _voice_buttons, _on_voice],
		["Hand moving", ["On", "Off"], _hand_move_buttons, _on_hand_move],
		["Range grab", ["On", "Off"], _range_grab_buttons, _on_range_grab],
	]
	# Rows of ROW_H buttons SET_STEP apart, the first one starting a few cm under the tabs.
	for r in rows.size():
		var y := _set_y(r)
		_text(p, rows[r][0], 0.026, Vector3(-0.29, y, 0), Color(0.8, 0.8, 0.85))
		var opts: Array = rows[r][1]
		for i in opts.size():
			var b := _button(p, opts[i], Vector2(0.16, ROW_H), Vector3(-0.06 + i * 0.17, y, 0), KEY, (rows[r][3] as Callable).bind(i))
			(rows[r][2] as Array).append(b)
	var hy := _set_y(rows.size())
	_text(p, "Eye height", 0.026, Vector3(-0.29, hy, 0), Color(0.8, 0.8, 0.85))
	_button(p, "Lower", Vector2(0.16, ROW_H), Vector3(-0.06, hy, 0), KEY, func() -> void: main.nudge_view_height(-0.1))
	_button(p, "Standing", Vector2(0.16, ROW_H), Vector3(0.11, hy, 0), KEY, func() -> void: main.reset_view_height())
	_button(p, "Higher", Vector2(0.16, ROW_H), Vector3(0.28, hy, 0), KEY, func() -> void: main.nudge_view_height(0.1))
	# The mic's level: a bar to the right of the voice chat buttons.
	var my := _set_y(3)
	_mic_label = _text(p, "Mic", 0.02, Vector3(MIC_X, my + 0.019, 0), Color(0.7, 0.7, 0.75))
	_mic_bar = MeshInstance3D.new()
	_mic_bar.mesh = Kit.box_mesh(Vector3(MIC_W, 0.02, 0.005))
	_mic_bar.material_override = Kit.flat(Color(0.3, 0.9, 0.4))
	_mic_bar.position = Vector3(MIC_X, my - 0.006, 0)
	p.add_child(_mic_bar)
	var hint := _text(p, "\"My room\" = passthrough, with the furniture and games in your real room.", 0.017, Vector3(0, -H / 2 + 0.024, 0), Color(0.6, 0.6, 0.65), W - 0.1)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


const ROW_H := 0.052
const ROW_STEP := 0.068
const SET_STEP := 0.058   # the Settings page's rows: closer, so seven fit
const MIC_X := 0.315   # the mic level bar (Settings): its middle, and its length at full level
const MIC_W := 0.17


## The middle of a Settings or Debug row: row 0 starts 2.5 cm under the tabs.
func _row_y(r: int) -> float:
	return TOP - 0.025 - ROW_H / 2.0 - r * ROW_STEP


## The middle of a Settings row.
func _set_y(r: int) -> float:
	return TOP - 0.025 - ROW_H / 2.0 - r * SET_STEP


## The Debug page: the refresh rate, the 3D render scale, the performance monitor and switches
## that turn costly things off on this headset (debug.gd), to find what costs frames.
func _build_debug(p: Node3D) -> void:
	var y := _row_y(0)
	_text(p, "Refresh rate", 0.026, Vector3(-0.29, y, 0), Color(0.8, 0.8, 0.85))
	var rates: Array = Debug.REFRESH_RATES
	for i in rates.size():
		var hz: float = rates[i]
		_rate_buttons.append(_button(p, "%d Hz" % roundi(hz), Vector2(0.16, ROW_H), Vector3(-0.06 + i * 0.17, y, 0), KEY,
			_on_rate.bind(hz)))
	y = _row_y(1)
	_text(p, "Render scale", 0.026, Vector3(-0.29, y, 0), Color(0.8, 0.8, 0.85))
	var scales: Array = Debug.RENDER_SCALES
	for i in scales.size():
		var s: float = scales[i]
		_scale_buttons.append(_button(p, "%d%%" % roundi(s * 100.0), Vector2(0.16, ROW_H), Vector3(-0.06 + i * 0.17, y, 0), KEY,
			_on_scale.bind(s)))
	# The grid: the performance monitor first (one toggle), then the switches.
	var sw: Array = [["perf", "Perf monitor"]] + Debug.SWITCHES
	var cols := 3
	var bw := 0.255
	var bh := 0.04
	for i in sw.size():
		var key: String = sw[i][0]
		var pos := Vector3((i % cols - (cols - 1) / 2.0) * (bw + 0.012), _row_y(2) + 0.006 - (i / cols) * (bh + 0.008), 0)
		if key == "perf":
			_perf_buttons.append(_button(p, sw[i][1], Vector2(bw, bh), pos, KEY, func() -> void: _on_perf(not main.perf_monitor)))
		else:
			_switch_buttons[key] = _button(p, sw[i][1], Vector2(bw, bh), pos, KEY, _on_switch.bind(key))
	_debug_info = _text(p, "", 0.017, Vector3(0, -H / 2 + 0.03, 0), Color(0.6, 0.6, 0.65), W - 0.06)
	_debug_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


# ---------------------------------------------------------------- refresh

func refresh() -> void:
	if not is_inside_tree() or main == null:
		return
	var friends: int = main.avatars.size()
	match main.net.state:
		"online":
			if friends > 0:
				_status.text = "In room %s with %d %s" % [main.room_code, friends, "friend" if friends == 1 else "friends"]
			else:
				_status.text = "In room %s, waiting for friends to join..." % main.room_code
		"connecting":
			_status.text = "Connecting to room %s..." % main.room_code
		"error":
			_status.text = "Couldn't join: %s" % main.net.detail
		_:
			_status.text = "Playing solo - enter a code your friend also enters, then Join"
	_code_label.text = _code if _code != "" else "----"
	_join.enabled = _code.length() >= 3
	_join.set_text("Rejoin room" if main.net.state != "offline" and _code == main.room_code else "Join room")
	_leave.enabled = main.net.state != "offline"
	var names := PackedStringArray(["%s (you)" % main.player_name])
	for s: int in main.avatars:
		names.append(main.avatars[s].display_name)
	_people.text = "Here: " + ", ".join(names)
	_name_label.text = "Name: %s_" % _name
	for i in _swatches.size():
		(_swatches[i] as Button3D).active = i == main.color_index
		(_swatches[i] as Button3D).set_text("*" if i == main.color_index else "")
	for i in _turn_buttons.size():
		(_turn_buttons[i] as Button3D).active = (i == 0) == main.snap_turn
	for i in _speed_buttons.size():
		(_speed_buttons[i] as Button3D).active = i == main.speed_index
	for i in _hand_move_buttons.size():
		(_hand_move_buttons[i] as Button3D).active = (i == 0) == main.hand_moving
	for i in _range_grab_buttons.size():
		(_range_grab_buttons[i] as Button3D).active = (i == 0) == main.range_grab
	for i in _view_buttons.size():
		(_view_buttons[i] as Button3D).active = (i == 1) == main.passthrough
		(_view_buttons[i] as Button3D).enabled = i == 0 or main.passthrough_available()
	for i in _voice_buttons.size():
		(_voice_buttons[i] as Button3D).active = (i == 1) == main.voice.muted
	_friend_button.enabled = friends > 0
	_where.text = main.friends_whereabouts()
	refresh_music()
	_refresh_debug()
	_refresh_tune()


func _process(_delta: float) -> void:
	if visible and _page == "Settings":
		var lvl: float = 0.0 if main.voice.muted else main.voice.level
		_mic_bar.scale.x = maxf(lvl, 0.02)
		_mic_bar.position.x = MIC_X - MIC_W / 2.0 * (1.0 - _mic_bar.scale.x)
		_mic_label.text = "Mic" if main.voice.started else "Mic (off)"


# ---------------------------------------------------------------- actions

func _on_key(k: String) -> void:
	match k:
		"DEL":
			_code = _code.left(-1)
		"CLR":
			_code = ""
		_:
			if _code.length() < 6:
				_code += k
	refresh()


func _on_join() -> void:
	main.join_room(_code)
	refresh()


func _on_leave() -> void:
	main.leave_room()
	refresh()


func _on_travel(room: String) -> void:
	main.travel(room)


func _on_friend() -> void:
	main.travel_to_friend()


func _on_letter(c: String) -> void:
	if c == "DEL":
		_name = _name.left(-1)
	elif _name.length() < 14:
		_name += c if _name.length() == 0 else c.to_lower()
	refresh()


func _on_save_name() -> void:
	main.set_profile(_name, main.color_index)
	refresh()


func _on_color(i: int) -> void:
	main.set_profile(_name if _name.strip_edges() != "" else main.player_name, i)
	refresh()


func _on_turn(i: int) -> void:
	main.snap_turn = i == 0
	main.save_settings()
	refresh()


func _on_hand_move(i: int) -> void:
	main.hand_moving = i == 0
	main.save_settings()
	refresh()


func _on_range_grab(i: int) -> void:
	main.range_grab = i == 0
	main.save_settings()
	refresh()


func _on_speed(i: int) -> void:
	main.speed_index = i
	main.save_settings()
	refresh()


func _on_view(i: int) -> void:
	main.set_passthrough(i == 1)
	refresh()


func _on_voice(i: int) -> void:
	main.voice.muted = i == 1
	main.save_settings()
	refresh()


func _on_perf(on: bool) -> void:
	main.set_perf_monitor(on)
	refresh()


func _on_rate(hz: float) -> void:
	if not main.debug.set_refresh_rate(hz):
		main.notify("The headset doesn't offer %d Hz" % roundi(hz) if main.xr else "Refresh rate: headset only")
	refresh()


func _on_scale(s: float) -> void:
	main.debug.set_render_scale(s)
	refresh()


func _on_switch(key: String) -> void:
	main.debug.toggle(key)
	refresh()


func _refresh_debug() -> void:
	for b: Button3D in _perf_buttons:
		b.active = main.perf_monitor
		b.set_text("Perf monitor: %s" % ("on" if main.perf_monitor else "off"))
	var dbg: Node = main.debug
	if dbg == null:
		return
	var offered: Array = dbg.available_rates()
	for i in _rate_buttons.size():
		var hz: float = Debug.REFRESH_RATES[i]
		var b: Button3D = _rate_buttons[i]
		b.active = absf(hz - dbg.refresh_rate) < 0.5
		b.enabled = offered.any(func(r: float) -> bool: return absf(r - hz) < 0.5)
	for i in _scale_buttons.size():
		(_scale_buttons[i] as Button3D).active = is_equal_approx(Debug.RENDER_SCALES[i], dbg.render_scale)
	var off := PackedStringArray()
	for s: Array in Debug.SWITCHES:
		var b: Button3D = _switch_buttons[s[0]]
		var on: bool = dbg.on[s[0]]
		b.active = on
		if s[0] == "msaa":   # steps through the levels
			b.set_text("%s: %s" % [s[1], dbg.msaa_name()])
		else:
			b.set_text("%s: %s" % [s[1], "on" if on else "OFF"])
		if not on:
			off.append(s[1])
	var aa := ""
	if dbg.msaa != dbg.msaa_default and dbg.msaa != Viewport.MSAA_DISABLED:
		aa = "MSAA %s. " % dbg.msaa_name()
	if off.is_empty():
		_debug_info.text = aa + "Turn things off to see what costs frames (this headset only). Lit = on. Saved; the refresh rate and render scale aren't."
	else:
		var n: Vector2i = dbg.hidden_counts() if _page == "Debug" else Vector2i.ZERO
		_debug_info.text = "%sOff: %s (%d visuals, %d lights hidden)" % [aa, ", ".join(off), n.x, n.y]


# ---------------------------------------------------------------- tune

## The Tune page: a row per number on offer (main.tune, tune.gd): its name, - (a step down), a
## slider over its range, + (a step up), its value (gold once moved) and Reset (back to the
## code's value). TUNE_SHOWN rows show at a time; with more, the column on the right scrolls
## them (^, a scrollbar to drag, v). The bottom line lists what's been changed.
const TUNE_SHOWN := 6
const TUNE_STEP := 0.068
const TUNE_X := W / 2 - 0.03     # the scroll column's middle

var _tune_rows: Node3D
var _tune_ui: Array = []         # per row: [entry, slider, value label, row node, reset button]
var _tune_built := ""            # what the rows were built for (the registry's version, its size)
var _tune_scroll := 0            # the first row shown
var _tune_info: Label3D
var _tune_bar: Slider3D
var _tune_up: Button3D
var _tune_down: Button3D


func _build_tune(p: Node3D) -> void:
	_tune_rows = Node3D.new()
	p.add_child(_tune_rows)
	var top := _tune_y(0) + ROW_H / 2.0
	var bottom := _tune_y(TUNE_SHOWN - 1) - ROW_H / 2.0
	_tune_up = _button(p, "^", Vector2(0.03, 0.035), Vector3(TUNE_X, top - 0.0175, 0), KEY, _on_tune_scroll.bind(-1))
	_tune_down = _button(p, "v", Vector2(0.03, 0.035), Vector3(TUNE_X, bottom + 0.0175, 0), KEY, _on_tune_scroll.bind(1))
	# The scrollbar: a slider stood on its end (its right end at the top).
	_tune_bar = Slider3D.new(top - bottom - 0.08, 0.03, func(v: float) -> void:
		_set_tune_scroll(roundi((1.0 - v) * _tune_most())))
	_tune_bar.position = Vector3(TUNE_X, (top + bottom) / 2.0, 0)
	_tune_bar.rotation.z = PI / 2.0
	p.add_child(_tune_bar)
	_tune_info = _text(p, "", 0.016, Vector3(0, -H / 2 + 0.035, 0), Color(0.6, 0.6, 0.65), W - 0.06)
	_tune_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


## The middle of the k-th row shown.
func _tune_y(k: int) -> float:
	return TOP - 0.035 - k * TUNE_STEP


## How far the rows can scroll (rows past the first TUNE_SHOWN).
func _tune_most() -> int:
	return maxi(0, _tune_ui.size() - TUNE_SHOWN)


func _on_tune_scroll(d: int) -> void:
	_set_tune_scroll(_tune_scroll + d)


func _set_tune_scroll(first: int) -> void:
	_tune_scroll = clampi(first, 0, _tune_most())
	_place_tune_rows()


## Puts the rows shown in their places and hides the rest (hidden, they can't be pressed).
func _place_tune_rows() -> void:
	for i in _tune_ui.size():
		var row: Node3D = _tune_ui[i][3]
		var k := i - _tune_scroll
		row.visible = k >= 0 and k < TUNE_SHOWN
		row.position.y = _tune_y(clampi(k, 0, TUNE_SHOWN - 1))
	var scrolls := _tune_most() > 0
	_tune_bar.visible = scrolls
	_tune_up.visible = scrolls
	_tune_down.visible = scrolls
	_tune_up.enabled = _tune_scroll > 0
	_tune_down.enabled = _tune_scroll < _tune_most()
	_tune_bar.set_value(1.0 - float(_tune_scroll) / maxf(_tune_most(), 1))


## Rebuilds the rows when the registry has changed, then shows the values.
func _refresh_tune() -> void:
	var tune: Node = main.get("tune")
	if tune == null or _tune_rows == null:
		return
	var all: Array[Dictionary] = tune.live()
	var acts: Array[Dictionary] = tune.live_actions()
	var key := "%d/%d/%d" % [tune.version, all.size(), acts.size()]
	if key != _tune_built:
		_tune_built = key
		for c in _tune_rows.get_children():
			c.queue_free()
		_tune_ui.clear()
		for a: Dictionary in acts:
			_tune_action_row(a)
		for e: Dictionary in all:
			_tune_row(e)
	_set_tune_scroll(_tune_scroll)
	_tune_values()


func _tune_row(e: Dictionary) -> void:
	var tune: Node = main.tune
	var row := Node3D.new()
	_tune_rows.add_child(row)
	# (Not wrapped: a wrapped label's lines are centred as a block on its position.)
	var name_l := _text(row, "%s:\n%s" % [e.section, e.label], 0.017, Vector3(-W / 2 + 0.025, 0, 0), Color(0.8, 0.8, 0.85))
	name_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_button(row, "-", Vector2(0.04, 0.045), Vector3(-0.135, 0, 0), KEY, func() -> void:
		tune.nudge(e, -1.0)
		_tune_values())
	var s := Slider3D.new(0.24, 0.045, func(v: float) -> void:
		tune.set_value(e, lerpf(e.lo, e.hi, v))
		_tune_values())
	s.position = Vector3(0.01, 0, 0)
	row.add_child(s)
	_button(row, "+", Vector2(0.04, 0.045), Vector3(0.155, 0, 0), KEY, func() -> void:
		tune.nudge(e, 1.0)
		_tune_values())
	var val := _text(row, "", 0.021, Vector3(0.225, 0, 0), Color.WHITE)
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var reset := _button(row, "Reset", Vector2(0.07, 0.045), Vector3(0.315, 0, 0), KEY, func() -> void:
		tune.reset(e)
		_tune_values())
	_tune_ui.append([e, s, val, row, reset])


## An action's row (tune.add_action): its name and a button that runs it. In _tune_ui as
## [action, null, null, row node, button].
func _tune_action_row(a: Dictionary) -> void:
	var tune: Node = main.tune
	var row := Node3D.new()
	_tune_rows.add_child(row)
	var name_l := _text(row, "%s:\n%s" % [a.section, a.label], 0.017, Vector3(-W / 2 + 0.025, 0, 0), Color(0.8, 0.8, 0.85))
	name_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	var go := _button(row, str(a.get("button", "Start / stop")), Vector2(0.2, 0.045), Vector3(0.09, 0, 0), KEY, func() -> void:
		tune.run(a))
	_tune_ui.append([a, null, null, row, go])


## The rows' sliders, values and Reset buttons, and the line of changes at the bottom.
func _tune_values() -> void:
	var tune: Node = main.get("tune")
	if tune == null:
		return
	var changed := PackedStringArray()
	for row: Array in _tune_ui:
		if row[1] == null:
			continue   # (an action)
		var e: Dictionary = row[0]
		var v: float = tune.value(e)
		var moved := not is_equal_approx(v, e.default)
		(row[1] as Slider3D).set_value(inverse_lerp(e.lo, e.hi, v))
		(row[2] as Label3D).text = Tune.text(e, v)
		(row[2] as Label3D).modulate = Color(1.0, 0.85, 0.45) if moved else Color.WHITE
		(row[4] as Button3D).active = moved
		if moved:
			changed.append("%s %s" % [e.prop, Tune.text(e, v)])
	if _tune_ui.is_empty():
		_tune_info.text = "Nothing to tune right now (a script offers a number with main.tune.add)."
	elif changed.is_empty():
		_tune_info.text = "Drag a slider (hold the trigger or pinch) or use - and +. Not saved: a restart goes back to the code's values."
	else:
		_tune_info.text = "Changed: " + ", ".join(changed)


# ---------------------------------------------------------------- moving it

## The bar under the panel. Grab it (grip, or a fist with a bare hand) and the menu goes with your
## hand, kept upright; let go to leave it there. Or point the laser at it and hold the trigger (a
## pinch): it rides the laser, the spot you took it by staying that far along it, turned to face
## you, until you let go. It lights up while the laser is on it or it's held.
class Grip extends MeshInstance3D:
	## How quickly the menu catches up with the laser (1/s): smooths the pointer's shake, which
	## grows with distance.
	const CARRY_EASE := 18.0
	var menu: Node3D
	var half := 0.15
	var _hand: Node3D
	var _offset := Transform3D.IDENTITY
	var _laser_hand: Node3D = null
	var _grab_local := Vector3.ZERO   # where the laser took hold, in the menu's frame
	var _laser_at := Vector3.ZERO     # where the laser holds that spot now (world)
	var _mat: StandardMaterial3D
	var _color: Color
	var _hover_frame := -100
	var _lit := false

	func _init(m: Node3D, width: float, color: Color) -> void:
		menu = m
		half = width / 2.0
		_color = color
		_mat = Kit.flat(color).duplicate()   # its own: it lights up (only its colour changes)
		material_override = _mat
		add_to_group("grabbable")
		add_child(GripHit.new(self, Vector3(width + 0.02, 0.05, 0.03)))

	func _ready() -> void:
		set_process(false)

	## How far p (world) is from the bar, or INF while the menu's shut.
	func grab_distance(p: Vector3) -> float:
		if not menu.visible:
			return INF
		var l := to_local(p)
		return (l - Vector3(clampf(l.x, -half, half), 0, 0)).length()

	func on_grab(hand: Node) -> bool:
		_hand = hand
		_laser_hand = null   # (a hand on it takes over from a laser)
		_offset = _hand.global_transform.affine_inverse() * menu.global_transform
		set_process(true)
		return true

	func on_release(_hand_released: Node) -> void:
		_hand = null

	## The laser is on it (every physics tick it is).
	func hover() -> void:
		_hover_frame = Engine.get_physics_frames()
		set_process(true)

	func laser_grab(hand: Node3D, at: Vector3) -> bool:
		if _hand != null or not menu.visible:
			return false
		_laser_hand = hand
		_grab_local = menu.to_local(at)
		_laser_at = at
		set_process(true)
		return true

	func laser_move(hand: Node3D, at: Vector3) -> void:
		if hand == _laser_hand:
			_laser_at = at

	func laser_release(hand: Node3D) -> void:
		if hand == _laser_hand:
			_laser_hand = null

	func _process(delta: float) -> void:
		var lit := _hand != null or _laser_hand != null or Engine.get_physics_frames() - _hover_frame <= 2
		if lit != _lit:
			_lit = lit
			_mat.albedo_color = _color.lightened(0.4) if lit else _color
		if _hand != null and is_instance_valid(_hand):
			var t := _hand.global_transform * _offset
			var z := t.basis.z.normalized()
			var x := Vector3.UP.cross(z)
			if x.length_squared() < 0.0001:
				return   # (faced straight up or down: hold the last)
			x = x.normalized()
			menu.global_transform = Transform3D(Basis(x, z.cross(x), z), t.origin)
		elif _laser_hand != null:
			if not is_instance_valid(_laser_hand) or not menu.visible:
				_laser_hand = null
				return
			# Its middle facing the eyes, upright, with the spot the laser took hold of where the
			# laser is.
			var cam: Node3D = menu.main.get("camera") if menu.main else null
			var mid := _laser_at - menu.global_basis * _grab_local
			var z := (cam.global_position - mid) if cam else menu.global_basis.z
			var x := Vector3.UP.cross(z)
			if x.length_squared() < 0.0001:
				return
			x = x.normalized()
			z = z.normalized()
			var b := Basis(x, z.cross(x), z)
			var want := Transform3D(b, _laser_at - b * _grab_local)
			menu.global_transform = menu.global_transform.interpolate_with(want, 1.0 - exp(-CARRY_EASE * delta))
		elif not lit:
			set_process(false)


## The Grip's target for the lasers (LAYER_UI, off while hidden, like a Button3D's): passes the
## laser's hover, grab, moves and letting go on to the bar.
class GripHit extends StaticBody3D:
	var grip: Grip

	func _init(g: Grip, size: Vector3) -> void:
		grip = g
		collision_layer = Kit.LAYER_UI
		collision_mask = 0
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = size
		cs.shape = box
		add_child(cs)

	func _notification(what: int) -> void:
		if what == NOTIFICATION_VISIBILITY_CHANGED:
			collision_layer = Kit.LAYER_UI if is_visible_in_tree() else 0

	func hover() -> void:
		grip.hover()

	func laser_grab(hand: Node3D, at: Vector3) -> bool:
		return grip.laser_grab(hand, at)

	func laser_move(hand: Node3D, at: Vector3) -> void:
		grip.laser_move(hand, at)

	func laser_release(hand: Node3D) -> void:
		grip.laser_release(hand)
