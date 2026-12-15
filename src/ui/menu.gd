extends Node3D
## The floating menu (Y or the menu button opens/closes it; it appears in front of you).
## Pages: Home (room code + join/leave + who's here), Travel, Me (name + colour), Music (the
## jukebox's song and each speaker zone's volume, from anywhere; its Search songs button opens
## Songs: search the jukebox's songs and your own, play or queue them, the album art and the
## shared queue; it has no tab of its own), Settings, Debug (the
## performance monitor and switches that turn costly things off on this headset: debug.gd), Tune
## (sliders for the numbers scripts offer up with main.tune.add: tune.gd).

const Kit := preload("res://src/core/kit.gd")
const Button3D := preload("res://src/ui/button3d.gd")
const ZoneControl := preload("res://src/ui/zone_control.gd")
const Jukebox := preload("res://src/hangout/jukebox.gd")
const Debug := preload("res://src/debug/debug.gd")
const Slider3D := preload("res://src/ui/slider3d.gd")
const Tune := preload("res://src/debug/tune.gd")
const TuneList := preload("res://src/ui/tune_list.gd")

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
var _hand_menu_buttons: Array = []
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
# The Songs page.
const ROWS := 6
const TYPED_ROWS := 3
var _query := ""
var _typing := false
var _results: Array = []
var _first := 0
var _searched := false
var _lib_browse: Node3D
var _lib_typing: Node3D
var _lib_title: Label3D
var _lib_artist: Label3D
var _lib_source: Label3D
var _lib_play: Button3D
var _search_button: Button3D
var _page_label: Label3D
var _queue_label: Label3D
var _query_label: Label3D
var _count_label: Label3D
var _prev_page: Button3D
var _next_page: Button3D
## The A-Z strip down the Songs page's left side: "#" then the letters, and their buttons.
const LETTERS := "#ABCDEFGHIJKLMNOPQRSTUVWXYZ"
var _letter_buttons: Array = []
## Rows of [play button, queue button] (browse) and while typing; queue rows [button, remove].
var _result_rows: Array = []
var _typed_rows: Array = []
var _queue_rows: Array = []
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
	# The lasers stop on the panel too, so they stay on in the gaps between buttons.
	add_child(PanelHit.new(Vector3(W, H, 0.004), Vector3(0, 0, -0.012)))
	# The bar under it to grab and move it by, by hand or with the laser (Grip).
	var grip := Grip.new(self, GRIP_W, Color(0.55, 0.58, 0.66))
	grip.mesh = Kit.rbox_mesh(Vector3(GRIP_W, 0.024, 0.016), 0.008)
	grip.position = Vector3(0, -H / 2 - 0.035, 0)
	grip.layers = Kit.VIS_ALL
	add_child(grip)
	Kit.add_label(self, "SAM & DEAN WORLDWIDE", 0.032, Vector3(-W / 2 + 0.23, H / 2 - 0.035, 0), 0.0, Color(0.95, 0.8, 0.45))
	_button(self, "X", Vector2(0.06, 0.05), Vector3(W / 2 - 0.045, H / 2 - 0.04, 0), STOP, close)
	var names := ["Home", "Travel", "Me", "Music", "Settings", "Debug", "Tune"]
	# local.env TUNE_TAB=off (main.tune_tab) leaves the Tune tab out; its page is still built (and
	# the rest re-centre), so show_page("Tune") and the big Tune panels' code keep working.
	var tabbed := names.filter(func(n: String) -> bool: return n != "Tune" or main == null or main.tune_tab)
	for i in tabbed.size():
		var n: String = tabbed[i]
		_tabs[n] = _button(self, n, Vector2(TAB_W, 0.05), Vector3((i - (tabbed.size() - 1) / 2.0) * (TAB_W + 0.006), TAB_Y, 0), TAB, show_page.bind(n))
	for n: String in names + ["Songs"]:
		var page := Node3D.new()
		add_child(page)
		_pages[n] = page
	_build_home(_pages["Home"])
	_build_travel(_pages["Travel"])
	_build_me(_pages["Me"])
	_build_music(_pages["Music"])
	_build_library(_pages["Songs"])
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
		if _tabs.has(k):
			(_tabs[k] as Button3D).active = k == n or (k == "Music" and n == "Songs")
	if n == "Songs" and not _searched:
		_do_search()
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


## Opens the menu on the Songs page (typing: with the keyboard up).
func open_library(head: Transform3D, typing := false) -> void:
	open_at(head)
	show_page("Songs")
	_set_typing(typing)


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
	_button(p, "Prev", Vector2(0.15, 0.042), Vector3(-0.32, y, 0), KEY, jb.prev_song)
	_music_play = _button(p, "Play", Vector2(0.15, 0.042), Vector3(-0.16, y, 0), GO, jb.toggle_play)
	_button(p, "Next", Vector2(0.15, 0.042), Vector3(0.0, y, 0), KEY, jb.next_song)
	_button(p, "My music", Vector2(0.15, 0.042), Vector3(0.16, y, 0), Color(0.45, 0.25, 0.5), jb.my_music)
	_button(p, "Search songs", Vector2(0.15, 0.042), Vector3(0.32, y, 0), Color(0.2, 0.35, 0.6), show_page.bind("Songs"))
	for z in ZoneControl.ZONES.size():
		var zc := ZoneControl.new(jb, z, 0.4, 0.042)
		zc.position = Vector3(-0.205 + (z % 2) * 0.41, y - 0.055 - (z / 2) * 0.05, 0)
		p.add_child(zc)


func refresh_music() -> void:
	var jb: Node = main.modules.get("jb") if main else null
	if _now_playing == null or jb == null:
		return
	_now_playing.text = jb.status_text()
	var b := int(jb.current.get("b", -1))
	for i in _song_buttons.size():
		(_song_buttons[i] as Button3D).active = jb.playing and i == b
	_music_play.set_text("Stop" if jb.playing else "Play")
	_refresh_library(jb)


## The Songs page. Browsing: the album art and the song on now with Play / Skip / My music
## (shuffle) / Clear queue, the search button, a page of results (press one to play it now, + Q to
## queue it) and the queue (press one to play it now, x to take it out). Typing: the search,
## the first results and a keyboard.
func _build_library(p: Node3D) -> void:
	var jb: Node = main.modules.get("jb")
	if jb == null:
		return
	_lib_browse = Node3D.new()
	p.add_child(_lib_browse)
	_lib_typing = Node3D.new()
	_lib_typing.visible = false
	p.add_child(_lib_typing)
	var bp := _lib_browse
	var quad := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(0.15, 0.15)
	quad.mesh = qm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_texture = jb.art.texture
	quad.material_override = m
	quad.layers = Kit.VIS_ALL
	quad.position = Vector3(-0.33, 0.095, 0)
	bp.add_child(quad)
	_lib_title = _left(bp, 0.026, Vector3(-0.235, 0.172, 0), 0.64, Color(1, 0.92, 0.75))
	_lib_artist = _left(bp, 0.019, Vector3(-0.235, 0.125, 0), 0.64, Color(0.85, 0.85, 0.9))
	_lib_source = _left(bp, 0.016, Vector3(-0.235, 0.096, 0), 0.64, Color(0.6, 0.75, 0.95))
	_lib_play = _button(bp, "Play", Vector2(0.12, 0.045), Vector3(-0.17, 0.04, 0), GO, jb.toggle_play)
	_button(bp, "Skip", Vector2(0.12, 0.045), Vector3(-0.04, 0.04, 0), KEY, jb.next_song)
	_button(bp, "My music", Vector2(0.18, 0.045), Vector3(0.12, 0.04, 0), Color(0.45, 0.25, 0.5), jb.my_music)
	_button(bp, "Clear queue", Vector2(0.16, 0.045), Vector3(0.32, 0.04, 0), STOP, jb.clear_queue)
	_search_button = _button(bp, "", Vector2(0.39, 0.04), Vector3(-0.215, -0.02, 0), Color(0.2, 0.35, 0.6), _set_typing.bind(true))
	_queue_label = _text(bp, "", 0.02, Vector3(0.21, -0.02, 0), Color(0.95, 0.8, 0.45))
	for i in ROWS:
		var y := -0.062 - i * 0.037
		var play := _button(bp, "", Vector2(0.32, 0.032), Vector3(-0.25, y, 0), Color(0.3, 0.16, 0.2), _on_result.bind(i, false))
		var add := _button(bp, "+ Q", Vector2(0.065, 0.032), Vector3(-0.0475, y, 0), Color(0.2, 0.45, 0.3), _on_result.bind(i, true))
		_result_rows.append([play, add])
		var qb := _button(bp, "", Vector2(0.33, 0.032), Vector3(0.18, y, 0), Color(0.22, 0.24, 0.32), _on_queue_row.bind(i, false))
		var qx := _button(bp, "x", Vector2(0.05, 0.032), Vector3(0.38, y, 0), STOP, _on_queue_row.bind(i, true))
		_queue_rows.append([qb, qx])
	_prev_page = _button(bp, "Prev", Vector2(0.1, 0.034), Vector3(-0.36, -0.29, 0), KEY, _on_page.bind(-1))
	_page_label = _text(bp, "", 0.017, Vector3(-0.215, -0.29, 0), Color(0.75, 0.75, 0.8))
	_next_page = _button(bp, "More", Vector2(0.1, 0.034), Vector3(-0.07, -0.29, 0), KEY, _on_page.bind(1))
	var hint := _text(bp, "Press a song to play it now. Its owner's headset sends it to everyone.", 0.014, Vector3(0.21, -0.29, 0),
		Color(0.6, 0.6, 0.65), 0.38)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_build_letters(bp)
	# Typing.
	var tp := _lib_typing
	_query_label = _left(tp, 0.03, Vector3(-0.41, 0.18, 0), 0.6, Color.WHITE)
	_count_label = _text(tp, "", 0.02, Vector3(0.3, 0.165, 0), Color(0.75, 0.75, 0.8))
	for i in TYPED_ROWS:
		var y := 0.115 - i * 0.038
		var play := _button(tp, "", Vector2(0.66, 0.032), Vector3(-0.08, y, 0), Color(0.3, 0.16, 0.2), _on_result.bind(i, false))
		var add := _button(tp, "+ Queue", Vector2(0.14, 0.032), Vector3(0.33, y, 0), Color(0.2, 0.45, 0.3), _on_result.bind(i, true))
		_typed_rows.append([play, add])
	var rows := ["1234567890", "QWERTYUIOP", "ASDFGHJKL", "ZXCVBNM"]
	for r in rows.size():
		var row: String = rows[r]
		for i in row.length():
			var x := -0.36 + i * 0.08 + maxi(r - 1, 0) * 0.03
			_button(tp, row[i], Vector2(0.07, 0.048), Vector3(x, -0.005 - r * 0.055, 0), KEY, _on_search_key.bind(row[i]))
	_button(tp, "SPACE", Vector2(0.24, 0.048), Vector3(-0.25, -0.235, 0), KEY, _on_search_key.bind(" "))
	_button(tp, "DEL", Vector2(0.12, 0.048), Vector3(-0.04, -0.235, 0), KEY, _on_search_key.bind("DEL"))
	_button(tp, "CLEAR", Vector2(0.12, 0.048), Vector3(0.1, -0.235, 0), KEY, _on_search_key.bind("CLR"))
	_button(tp, "Done", Vector2(0.16, 0.048), Vector3(0.29, -0.235, 0), GO, _set_typing.bind(false))


## The A-Z strip: a column of letter buttons on a backing of its own just outside the panel's
## left edge (the page has no room inside it), the full height of the panel. A letter jumps the
## list to the first song filed under it (by artist, as the list is sorted); letters with no
## songs are dimmed.
func _build_letters(parent: Node3D) -> void:
	var sw := 0.07
	var x := -W / 2.0 - 0.006 - sw / 2.0
	var back := MeshInstance3D.new()
	back.mesh = Kit.box_mesh(Vector3(sw, H, 0.01))
	back.material_override = Kit.flat(Color(0.07, 0.08, 0.11))
	back.position = Vector3(x, 0, -0.012)
	back.layers = Kit.VIS_ALL
	parent.add_child(back)
	parent.add_child(PanelHit.new(Vector3(sw, H, 0.004), Vector3(x, 0, -0.012)))
	var pitch := (H - 0.016) / LETTERS.length()
	for i in LETTERS.length():
		var y := H / 2.0 - 0.008 - pitch * (i + 0.5)
		# Single letters, so the text can nearly fill the button.
		var b := Button3D.new(LETTERS[i], Vector2(sw - 0.01, pitch - 0.003), KEY, _jump_to.bind(LETTERS[i]), pitch * 0.8)
		b.position = Vector3(x, y, 0)
		parent.add_child(b)
		_letter_buttons.append(b)


func _jump_to(letter: String) -> void:
	var jb: Node = main.modules.get("jb")
	if not _searched:
		_do_search()
	_first = clampi(jb.letter_start(_results, letter), 0, maxi(_results.size() - 1, 0))
	_show_results()


## Dim the letters no song is filed under.
func _mark_letters() -> void:
	var jb: Node = main.modules.get("jb")
	for i in _letter_buttons.size():
		var at: int = jb.letter_start(_results, LETTERS[i])
		var next: int = _results.size() if i == LETTERS.length() - 1 else jb.letter_start(_results, LETTERS[i + 1])
		(_letter_buttons[i] as Button3D).enabled = next > at


## A left-aligned label `width` wide, its top-left corner at pos (a left-aligned Label3D's text
## starts at its position).
func _left(parent: Node3D, height: float, pos: Vector3, width: float, color: Color) -> Label3D:
	var l := _text(parent, "", height, pos, color, width)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	l.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	return l


static func _short(t: String, n: int) -> String:
	return t if t.length() <= n else t.left(n - 3).strip_edges() + "..."


func _set_typing(on: bool) -> void:
	_typing = on
	if _lib_typing:
		_lib_typing.visible = on
		_lib_browse.visible = not on
	_show_results()


func _on_search_key(k: String) -> void:
	match k:
		"DEL":
			_query = _query.left(-1)
		"CLR":
			_query = ""
		_:
			if _query.length() < 40 and not (k == " " and (_query == "" or _query.ends_with(" "))):
				_query += k.to_lower()
	_do_search()


func _do_search() -> void:
	var jb: Node = main.modules.get("jb") if main else null
	if jb == null:
		return
	_results = jb.search(_query)
	_first = 0
	_searched = true
	_mark_letters()
	_show_results()


## The jukebox found my songs (or found them again).
func library_changed() -> void:
	if _searched:
		var keep := _first
		_do_search()
		_first = clampi(keep, 0, maxi(_results.size() - 1, 0))
		_show_results()


func _on_page(d: int) -> void:
	_first = clampi(_first + d * ROWS, 0, maxi(_results.size() - 1, 0))
	_show_results()


## A result's play or queue button (row i of the rows showing).
func _on_result(i: int, add: bool) -> void:
	var at := i + (0 if _typing else _first)
	if at >= _results.size():
		return
	var jb: Node = main.modules.get("jb")
	var e: Dictionary = jb.entry_for(_results[at])
	if add:
		jb.enqueue(e)
	else:
		jb.play_entry(e)
		if _typing:
			_set_typing(false)


func _on_queue_row(i: int, remove: bool) -> void:
	var jb: Node = main.modules.get("jb")
	if i >= jb.queue.size():
		return
	var id := str(jb.queue[i].get("id", ""))
	if remove:
		jb.unqueue(id)
	else:
		jb.play_queued(id)


func _result_text(r: Dictionary, n: int) -> String:
	var jb: Node = main.modules.get("jb")
	return _short(jb.song_name(r), n) + ("" if r.has("p") else "  (jukebox)")


func _show_results() -> void:
	if _lib_browse == null:
		return
	var jb: Node = main.modules.get("jb")
	var lib_n: int = jb.library.size()
	_search_button.set_text("Search: %s_" % _query if _query != "" else "Search songs (title, artist, album)")
	for i in ROWS:
		var at := _first + i
		var shown := at < _results.size()
		for b: Button3D in _result_rows[i]:
			b.visible = shown
		if shown:
			(_result_rows[i][0] as Button3D).set_text(_result_text(_results[at], 34))
	if _results.is_empty():
		_page_label.text = "No songs match" if _query != "" else ("Looking for your music..." if jb.scanning else "No songs yet")
	else:
		_page_label.text = "%d-%d of %d" % [_first + 1, mini(_first + ROWS, _results.size()), _results.size()]
	_prev_page.enabled = _first > 0
	_next_page.enabled = _first + ROWS < _results.size()
	_query_label.text = "Search: %s_" % _query
	if _query == "" and lib_n == 0:
		_count_label.text = "Looking..." if jb.scanning else "No music of yours found"
	else:
		_count_label.text = "%d %s" % [_results.size(), "song" if _results.size() == 1 else "songs"]
	for i in TYPED_ROWS:
		var shown := i < _results.size()
		for b: Button3D in _typed_rows[i]:
			b.visible = shown
		if shown:
			(_typed_rows[i][0] as Button3D).set_text(_result_text(_results[i], 70))


func _refresh_library(jb: Node) -> void:
	if _lib_title == null:
		return
	var on: bool = jb.playing and not jb.current.is_empty()
	var e: Dictionary = jb.current
	_lib_title.text = _short(str(e.get("ti", "")), 44) if on else "Nothing playing"
	var al := str(e.get("al", ""))
	_lib_artist.text = (str(e.get("ar", "")) + ("  ·  " + al if al != "" else "")) if on else "Search below, or shuffle your own music"
	_lib_source.text = jb.source_text()
	_lib_play.set_text("Stop" if jb.playing else "Play")
	var q: Array = jb.queue
	_queue_label.text = "Up next (%d)" % q.size() if not q.is_empty() else "Up next: nothing queued"
	for i in ROWS:
		var shown := i < q.size()
		for b: Button3D in _queue_rows[i]:
			b.visible = shown
		if shown:
			var qe: Dictionary = q[i]
			var who := ""
			if int(qe.get("b", -1)) < 0 and int(qe.get("o", -1)) != main.me():
				who = "  (%s)" % main.name_of(int(qe.get("o", -1)))
			(_queue_rows[i][0] as Button3D).set_text("%d. %s%s" % [i + 1, _short(jb.song_name(qe), 30), who])


func _build_settings(p: Node3D) -> void:
	var rows := [
		["Turning", ["Snap", "Smooth"], _turn_buttons, _on_turn],
		["Walk speed", ["Slow", "Normal", "Fast"], _speed_buttons, _on_speed],
		["Surroundings", ["Mansion", "My room"], _view_buttons, _on_view],
		["Voice chat", ["Mic on", "Muted"], _voice_buttons, _on_voice],
		["Hand moving", ["On", "Off"], _hand_move_buttons, _on_hand_move],
		["Hand menu", ["On", "Off"], _hand_menu_buttons, _on_hand_menu],
		["Range grab", ["On", "Off"], _range_grab_buttons, _on_range_grab],
	]
	# Rows of SETTINGS_H buttons SETTINGS_STEP apart, the first one starting right under the tabs.
	for r in rows.size():
		var y := _row_y(r, SETTINGS_STEP, SETTINGS_UNDER)
		_text(p, rows[r][0], 0.026, Vector3(-0.29, y, 0), Color(0.8, 0.8, 0.85))
		var opts: Array = rows[r][1]
		for i in opts.size():
			var b := _button(p, opts[i], Vector2(0.16, SETTINGS_H), Vector3(-0.06 + i * 0.17, y, 0), KEY, (rows[r][3] as Callable).bind(i))
			(rows[r][2] as Array).append(b)
	var hy := _row_y(rows.size(), SETTINGS_STEP, SETTINGS_UNDER)
	_text(p, "Eye height", 0.026, Vector3(-0.29, hy, 0), Color(0.8, 0.8, 0.85))
	_button(p, "Lower", Vector2(0.16, SETTINGS_H), Vector3(-0.06, hy, 0), KEY, func() -> void: main.nudge_view_height(-0.1))
	_button(p, "Standing", Vector2(0.16, SETTINGS_H), Vector3(0.11, hy, 0), KEY, func() -> void: main.reset_view_height())
	_button(p, "Higher", Vector2(0.16, SETTINGS_H), Vector3(0.28, hy, 0), KEY, func() -> void: main.nudge_view_height(0.1))
	# The mic's level: a bar to the right of the voice chat buttons.
	var my := _row_y(3, SETTINGS_STEP, SETTINGS_UNDER)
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
## The Settings page's rows are lower buttons (SETTINGS_H), closer together, starting right under
## the tabs (SETTINGS_UNDER), so all nine (Hand menu and Range grab made it nine) fit above its note.
const SETTINGS_H := 0.042
const SETTINGS_STEP := 0.047
const SETTINGS_UNDER := 0.0
const MIC_X := 0.315   # the mic level bar (Settings): its middle, and its length at full level
const MIC_W := 0.17


## The middle of a Settings or Debug row: row 0 starts under (m) under the tabs.
func _row_y(r: int, step := ROW_STEP, under := 0.025) -> float:
	return TOP - under - ROW_H / 2.0 - r * step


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
	for i in _hand_menu_buttons.size():
		(_hand_menu_buttons[i] as Button3D).active = (i == 0) == main.hand_menu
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


## Hand menu Off: a bare hand can't open the menu (the palm-up pinch, the headset's own hand
## gesture), only a controller's menu button; a hand can still shut it.
func _on_hand_menu(i: int) -> void:
	main.hand_menu = i == 0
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

## The Tune page: a row per number on offer (main.tune, tune.gd) that isn't sent to a panel of
## its own (tune_panel.gd): its name, - (a step down), a slider over its range, + (a step up),
## its value (gold once moved) and Reset (back to the code's value); a button's row runs it. Six
## rows show at a time; with more, the column on the right scrolls them (^, a scrollbar to drag,
## v). The bottom line lists what's been changed. The rows are a TuneList (tune_list.gd).
var _tune: TuneList


func _build_tune(p: Node3D) -> void:
	_tune = TuneList.new()
	_tune.main = main
	_tune.position = Vector3(-W / 2, TOP - 0.035, 0)
	p.add_child(_tune)
	_tune.build()
	_tune.info.position = Vector3(0, -H / 2 + 0.035, 0) - _tune.position
	_tune.info.width = (W - 0.06) / _tune.info.pixel_size
	_tune.info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


func _refresh_tune() -> void:
	if _tune != null:
		_tune.refresh()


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


## The panel's back, for the lasers to stop on (LAYER_UI, off while hidden); pressing it does
## nothing.
class PanelHit extends StaticBody3D:
	func _init(size: Vector3, pos: Vector3) -> void:
		collision_layer = Kit.LAYER_UI
		collision_mask = 0
		position = pos
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = size
		cs.shape = box
		add_child(cs)

	func _notification(what: int) -> void:
		if what == NOTIFICATION_VISIBILITY_CHANGED or what == NOTIFICATION_ENTER_TREE:
			collision_layer = Kit.LAYER_UI if is_visible_in_tree() else 0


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
		# Also on entering the tree: one added under a hidden parent (a page or pane that's hidden)
		# gets no visibility notice, and would block the lasers unseen.
		if what == NOTIFICATION_VISIBILITY_CHANGED or what == NOTIFICATION_ENTER_TREE:
			collision_layer = Kit.LAYER_UI if is_visible_in_tree() else 0

	func hover() -> void:
		grip.hover()

	func laser_grab(hand: Node3D, at: Vector3) -> bool:
		return grip.laser_grab(hand, at)

	func laser_move(hand: Node3D, at: Vector3) -> void:
		grip.laser_move(hand, at)

	func laser_release(hand: Node3D) -> void:
		grip.laser_release(hand)
