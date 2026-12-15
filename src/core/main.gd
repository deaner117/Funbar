extends Node3D
## Sam and Dean Worldwide (project folder / package still "hangout-mansion"): a virtual mansion
## for friends in different places to hang out in together.
##
## Rooms: Grand Hall (sofas, a throwable cake), Game Room (air hockey, Connect Four, the arcade), Gym
## (basketball), Lounge (fireplace, jukebox, card table, the secret room behind a bookshelf, up
## its stair tower to the hallway and balcony), Patio (outdoors under a choice of nine skies:
## pool and diving tower, fire pit with marshmallows and firewood, BBQ, drinks cooler, string
## lights, speakers), Lawn (cornhole, hot tub). Throwable props and their
## interactions live in props.gd.
## Everyone who enters the same room code shares the mansion: avatars (head, body, hands),
## voice chat and the games go through the relay server (server/src/index.js).
##
## Movement: left stick walks (relative to where you look), right stick snap- or smooth-turns;
## you can also walk around physically. Walls stop you. A or X jumps (onto the bars and the high
## tables, over the balcony's railing). The menu (Y / menu button) has the room code, quick
## travel between rooms, your name and colour, and settings.
##
## Command line (after `--`), mostly for testing on the laptop:
##   --server=ws://127.0.0.1:8787  --room=1234  --name=Bot  --solo  --voice (mic on the PC)
##   --shots=<dir> (--only=<view>,<view> for some)  --nocull  --bench  --zfight (read by kit.gd)

const Kit := preload("res://src/core/kit.gd")
const Mansion := preload("res://src/house/mansion.gd")
const DiveTower := preload("res://src/hangout/dive_tower.gd")
const Hand := preload("res://src/player/hand.gd")
const HandModel := preload("res://src/player/hand_model.gd")
const Net := preload("res://src/core/net.gd")
const Avatar := preload("res://src/player/avatar.gd")
const Voice := preload("res://src/core/voice.gd")
const Menu := preload("res://src/ui/menu.gd")
const TunePanel := preload("res://src/ui/tune_panel.gd")
const AirHockey := preload("res://src/games/air_hockey.gd")
const ConnectFour := preload("res://src/games/connect_four.gd")
const Basketball := preload("res://src/games/basketball.gd")
const LawnGames := preload("res://src/games/lawn/lawn_games.gd")
const Jukebox := preload("res://src/hangout/jukebox.gd")
const Props := preload("res://src/hangout/props.gd")
const Gym := preload("res://src/games/gym.gd")
const Furniture := preload("res://src/house/furniture.gd")
const SkeeBall := preload("res://src/games/arcade/skeeball.gd")
const Hoops := preload("res://src/games/arcade/hoops.gd")
const Gallery := preload("res://src/games/arcade/gallery.gd")
const Pinball := preload("res://src/games/arcade/pinball.gd")
const Maze := preload("res://src/games/arcade/maze.gd")
const Racer := preload("res://src/games/arcade/racer.gd")
const Bartender := preload("res://src/characters/bartender.gd")
const HotTub := preload("res://src/hangout/hot_tub.gd")
const SecretRoom := preload("res://src/house/secret_room.gd")
const Upstairs := preload("res://src/house/upstairs.gd")
const Hookah := preload("res://src/hangout/hookah.gd")
const Pool := preload("res://src/hangout/pool.gd")
const RoomCull := preload("res://src/core/room_cull.gd")
const Skies := preload("res://src/house/sky.gd")
const Debug := preload("res://src/debug/debug.gd")
const PerfOverlay := preload("res://src/debug/perf_overlay.gd")
const Tune := preload("res://src/debug/tune.gd")

const DEFAULT_SERVER := "wss://hangout-mansion.usa-vs-vietnam-relay.workers.dev"
const SETTINGS_FILE := "user://settings.cfg"
## Debug settings for this PC's builds, not in git (see local.env.example). The mansion's export
## preset packs it into the APK when it exists, so a change needs a rebuild.
const LOCAL_ENV := "res://local.env"
const POSE_HZ := 15.0
const SPEEDS := [1.3, 2.2, 3.4]
const SNAP_ANGLE := PI / 6
## Jumping (A or X; Space on the laptop) and falling: see _vertical().
const JUMP_HEIGHT := 1.35   # up onto the bars and high tables (1.11 m) and over the balcony's railing
const GRAVITY := 13.0       # a bit more than real: a quicker hop and a shorter fall
const BOUNCE_HEIGHT := 2.4   # a jump off a diving board (DiveTower.Springboards) goes this high
const REBOUND := 0.5         # landing on one throws you back up at this much of the speed you hit it
const MIN_REBOUND := 2.0     # (m/s) below which you just land
const MAX_FALL := 9.0       # m/s: the 6.2 m off the balcony takes about 1 s
const STEP_DOWN := 0.25     # a floor dropping less than this in a tick is walked down; more, and you fall
const HEAD_ROOM := 0.15     # a jump stops rising with the eyes this far under a ceiling
const COYOTE := 0.12        # seconds after walking off an edge that you can still jump
## In the pool's water (_water_v): it slows a plunge (drag as the speed squared: a 9 m/s dive
## stops about 3 m down), you float back up, and in the deep end you tread water.
const WATER_DRAG := 0.75    # 1/m
const BUOYANCY := 4.0       # m/s²: below the surface you float back up...
const RISE := 1.2           # m/s: ...at most this fast
const FLOAT_EYES := 0.1     # treading water, your eyes are this far over it
## Climbing a ladder by hand (climb_grab): the most a hand pulls you in a tick (so a tracking
## glitch can't fling you), and how near the top your feet must be when you let go to step on.
const CLIMB_STEP := 0.2
const MANTLE := 0.4

var colors: Array = [Color("4f8cff"), Color("ff5d5d"), Color("3fcf7a"), Color("ffb02e"),
	Color("b46bff"), Color("ff6fb5"), Color("2ed6d6"), Color("f2f2f2")]

## Set by tests before adding to the tree: no XR, no settings file, no mouse capture.
var test_mode := false
var args := {}
## KEY -> value from local.env (empty in tests and in --shots and --bench runs).
var local_env := {}
var xr := false
var xr_interface: OpenXRInterface
var origin: XROrigin3D
var camera: XRCamera3D
var hands: Array = []
var body: CharacterBody3D
## How high your feet are: the floor under you (0 on the ground, the stairs' ramp and upstairs
## from upstairs.gd, the hot tub's floor), the top of something you jumped onto, or mid-jump.
## The world is shifted down by this much; the body stands on it (but for the tub's drop).
var floor_level := 0.0
var _vy := 0.0           # your vertical speed while in the air
var _airborne := false
var _coyote := 0.0       # time left to jump after leaving the floor (COYOTE while on it)
var _drop := 0.0         # the hot tub's floor under you (HotTub.floor_drop): the view goes down, the body doesn't
var _stride := 0.0       # how far the body moved this tick (_locomotion): how far up a slope the feet look
var _climb: Array = []   # [hand, ladder] for each hand holding a ladder, in the order they took hold: the last one pulls
var _climb_anchor := Vector3.ZERO   # where the pulling hand holds on (world)
var net: Net
var voice: Voice
var menu: Menu
## Whether the menu shows its Tune tab: local.env's TUNE_TAB=off hides it (read before the menu is
## built; tests and --shots runs ignore local.env, so they always have it).
var tune_tab := true
## The big Tune panels opened so far (toggle_tune_panel), by name.
var tune_panels := {}
var env: Environment
var sun: DirectionalLight3D
var mansion: Mansion
var modules := {}    # message prefix -> game module
var room_cull: RoomCull
## The Debug page's switches (local, saved) and the performance monitor.
var debug: Debug
## Numbers offered up for live tuning on the menu's Tune page (tune.gd).
var tune: Tune
var perf: PerfOverlay
var avatars := {}    # slot -> Avatar

# Settings (saved to user://settings.cfg).
var player_name := "Guest"
var color_index := 0
var room_code := ""
var server := DEFAULT_SERVER
var client_id := ""
var snap_turn := true
var speed_index := 1
var hand_moving := true   # bare hands: pinch-drag moves and turns you (off: only the sticks do)
var hand_menu := true     # bare hands: the left palm's pinch opens the menu (off: only a controller's button does)
var range_grab := false  # the grip at nothing near picks up what the hand aims at, from afar
var passthrough := false
var perf_monitor := false
var _debug_saved := {}   # the [debug] switches read before the Debug module exists

var my_slot := -1
var _pose_in := 0.0
var _turn_ready := true
var _body_snap := true
var _spawn_in := 8
var _notice: Label3D
var _notice_until := 0.0
var _pitch := 0.0
var _muted_on_load := false
var _spawned := false
var _height_checked := false
const STANDING_EYE := 1.65


func _ready() -> void:
	# Every lit material is made safe from the Quest's black squares as it enters the tree
	# (see Kit.SAFE_LIGHT).
	if not get_tree().node_added.is_connected(Kit.on_node_added):
		get_tree().node_added.connect(Kit.on_node_added)
	_parse_args()
	if not test_mode and not args.has("shots") and not args.has("bench") and not FileAccess.file_exists("user://bench"):
		local_env = read_env(LOCAL_ENV)
		if not local_env.is_empty():
			print("local.env: ", local_env)
		tune_tab = str(local_env.get("TUNE_TAB", "on")).strip_edges().to_lower() not in ["off", "0", "false", "no"]
	if not test_mode:
		load_settings()
	if args.has("name"):
		player_name = str(args["name"])
	if args.has("server"):
		server = str(args["server"])
	if args.has("room"):
		room_code = str(args["room"])
	if client_id == "":
		client_id = "%08x%08x" % [randi(), randi()]
		save_settings()
	if not test_mode:
		xr = _start_xr()
	_build_world()
	_build_rig()
	net = Net.new()
	add_child(net)
	net.welcomed.connect(_on_welcomed)
	net.peer_joined.connect(_on_peer_joined)
	net.peer_left.connect(_on_peer_left)
	net.received.connect(_on_received)
	net.received_bytes.connect(_on_bytes)
	net.state_changed.connect(_on_net_state)
	voice = Voice.new()
	voice.main = self
	voice.muted = _muted_on_load
	add_child(voice)
	tune = Tune.new()
	add_child(tune)
	_build_games()
	# local.env HOT_TUB_GUESTS: the guests out or away from the start (before joining a room, whose
	# own state then wins).
	var guests := str(local_env.get("HOT_TUB_GUESTS", "")).to_lower()
	if guests != "" and modules.has("ht"):
		modules["ht"].set_guests(guests in ["on", "1", "true", "yes"])
	if Kit.zfight:
		Kit.collect_faces(self)
		Kit.report_coplanar()
		get_tree().quit.call_deferred()
		return
	# Before the culling saves everyone's layers.
	_room_layers()
	# Don't draw the closed-off rooms when they can't be seen (--nocull turns this off).
	if not args.has("nocull"):
		room_cull = RoomCull.new()
		room_cull.main = self
		add_child(room_cull)
		room_cull.setup(mansion, modules)
	_split_lights()
	menu = Menu.new()
	menu.main = self
	add_child(menu)
	menu.visible = false
	_notice = Kit.label("", 0.035, Color.WHITE)
	_notice.outline_size = 10
	_notice.outline_modulate = Color(0, 0, 0, 0.8)
	_notice.no_depth_test = true
	_notice.render_priority = 10
	_notice.position = Vector3(0, -0.25, -1.2)
	camera.add_child(_notice)
	# Debug switches (after the room culling, which one of them turns off) and the monitor.
	# Screenshots always show everything (the saved switches are this PC's).
	if args.has("shots"):
		_debug_saved = {}
		perf_monitor = false
	debug = Debug.new()
	debug.main = self
	add_child(debug)
	debug.setup(_debug_saved)
	var off := PackedStringArray()
	for k: String in debug.on:
		if not debug.on[k] and k != "msaa":
			off.append(k)
	if not off.is_empty() or perf_monitor or debug.msaa != debug.msaa_default:
		print("Debug: switched off: %s; MSAA %s; performance monitor %s" % [
			", ".join(off), debug.msaa_name(), "on" if perf_monitor else "off"])
	if xr:
		print("Meta dynamic resolution: %s (local.env DYNAMIC_RESOLUTION, at build time)" % [
			"on" if PerfOverlay.dynamic_resolution() else "off"])
	perf = PerfOverlay.new()
	perf.main = self
	perf.visible = perf_monitor
	camera.add_child(perf)
	set_profile(player_name, color_index)
	if passthrough:
		set_passthrough(true)
	if xr and OS.get_name() == "Android":
		_request_mic()
	elif args.has("voice"):
		voice.start()
	if room_code != "" and not args.has("solo"):
		join_room(room_code)
	_shot_only = str(args.get("only", ""))
	if args.has("shots"):
		_take_shots.call_deferred(str(args["shots"]))
	# The headset ignores launch arguments, so there a file starts it (see docs/HANDOFF.md).
	if args.has("bench") or FileAccess.file_exists("user://bench"):
		DirAccess.remove_absolute("user://bench")
		_bench.call_deferred()


## --bench: stands at a few spots in turn and logs the frame rate and draw calls at each, with
## the room culling on and then off. The hot tub guests are brought out (the costlier case; the
## noguest files in user:// still leave them out, see docs/HANDOFF.md).
func _bench() -> void:
	for i in 300:
		await get_tree().process_frame
	if modules.has("ht"):
		modules["ht"].set_guests(true)
	var spots := [["lawn by the tub steps, facing the house", Vector3(3.6, 0, 27.0), 0.0],
		["in the tub, facing the house", Vector3(7.25, 0, 25.0), 0.0],
		["in the tub, facing the steps and patio", Vector3(8.6, 0, 26.0), PI / 2],
		["lawn west, facing the house", Vector3(-5.0, 0, 28.3), 0.0],
		["patio, facing the back door", Vector3(0.3, 0, 12.0), 0.0],
		["hall, facing the arcade", Vector3(0, 0, 4.0), 0.0],
		["gym, facing the lounge", Vector3(14.0, 0, 0.5), PI / 2]]
	for round_i in 2:
		for s: Array in spots:
			for cull: bool in [true, false]:
				if room_cull:
					room_cull.enabled = cull
				place_at(s[1], s[2])
				for i in 120:
					await get_tree().process_frame
				var t0 := Time.get_ticks_usec()
				var calls := 0
				var frames := 0
				while Time.get_ticks_usec() - t0 < 4000000:
					await get_tree().process_frame
					frames += 1
					calls += int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
				print("Bench: %s, culling %s: %.1f fps, %d draw calls" % [s[0], "on" if cull else "off",
					frames / ((Time.get_ticks_usec() - t0) / 1000000.0), calls / maxi(frames, 1)])
	if room_cull:
		room_cull.enabled = true
	print("Bench: done")


func _parse_args() -> void:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--"):
			var kv := a.substr(2).split("=", true, 1)
			args[kv[0]] = kv[1] if kv.size() > 1 else true


# ---------------------------------------------------------------- XR and the world

func _start_xr() -> bool:
	xr_interface = XRServer.find_interface("OpenXR") as OpenXRInterface
	if xr_interface == null or not xr_interface.is_initialized():
		print("OpenXR is not running: desktop mode (WASD + mouse, Space jumps).")
		return false
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	get_viewport().use_xr = true
	xr_interface.session_begun.connect(_on_session_begun)
	xr_interface.pose_recentered.connect(func() -> void:
		_body_snap = true
		_height_checked = false)
	return true


## The app asks for a floor-level tracking space, but if the runtime falls back to a
## head-relative one, y = 0 is wherever the head was and your eyes end up at floor level
## (inside the floor). Then lift the world so the head sits at standing height.
func _check_height() -> void:
	var head_y := camera.position.y
	print("Height: head is %.2f m above the tracking origin" % head_y)
	# Floor-level tracking puts the head well above 0 (even a headset resting on a low table);
	# a head-relative space starts it at ~0.
	if head_y < 0.25:
		set_view_height(STANDING_EYE)
		print("Height: tracking isn't floor-level; raised the view to %.2f m" % STANDING_EYE)


## Shifts the world vertically so the head is `eye` metres above the mansion floor.
func set_view_height(eye: float) -> void:
	origin.position.y = eye - camera.position.y + floor_level


func reset_view_height() -> void:
	set_view_height(STANDING_EYE)
	notify("Eye height %.2f m" % STANDING_EYE)


func nudge_view_height(dy: float) -> void:
	origin.position.y += dy
	notify("Eye height %.2f m" % camera.global_position.y)


func _on_session_begun() -> void:
	var rates := xr_interface.get_available_display_refresh_rates()
	var hz := 90.0 if 90.0 in rates else xr_interface.get_display_refresh_rate()
	if hz > 0.0:
		xr_interface.display_refresh_rate = hz
		Engine.physics_ticks_per_second = roundi(hz)
		if debug:
			debug.refresh_rate = hz
	print("Refresh rate: %s (available %s)" % [hz, rates])


func passthrough_available() -> bool:
	return xr and XRInterface.XR_ENV_BLEND_MODE_ALPHA_BLEND in xr_interface.get_supported_environment_blend_modes()


## "My room" mode: hide the mansion's walls/floors/grounds and show the real room behind the
## furniture and games.
func set_passthrough(on: bool) -> void:
	if on and not passthrough_available() and not test_mode:
		on = false
		notify("Passthrough isn't available here")
	passthrough = on
	if xr:
		get_viewport().transparent_bg = on
		xr_interface.environment_blend_mode = XRInterface.XR_ENV_BLEND_MODE_ALPHA_BLEND if on else XRInterface.XR_ENV_BLEND_MODE_OPAQUE
	env.background_mode = Environment.BG_COLOR if on else Environment.BG_SKY
	env.background_color = Color(0, 0, 0, 0)
	mansion.set_structure_visible(not on)
	save_settings()


func _build_world() -> void:
	# The sky itself, the sun's direction and colour and the ambient light are set by sky.gd
	# (Sunset at start: the old evening sky and low sun).
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	# The sun (or moon) only lights the outdoors (it casts no shadows, so it would otherwise
	# shine through the roofs).
	sun = DirectionalLight3D.new()
	sun.light_cull_mask = Kit.VIS_OUTDOOR
	sun.shadow_enabled = false
	add_child(sun)
	mansion = Mansion.new()
	add_child(mansion)
	mansion.build()


func _build_rig() -> void:
	origin = XROrigin3D.new()
	add_child(origin)
	camera = XRCamera3D.new()
	camera.near = 0.05
	camera.far = 250.0
	origin.add_child(camera)
	if not xr:
		camera.position.y = 1.6
	camera.current = true
	for t: StringName in [&"left_hand", &"right_hand"]:
		var h := Hand.new()
		h.tracker = t
		h.pose = &"aim"
		h.main = self
		h.visible = xr
		origin.add_child(h)
		h.menu_pressed.connect(toggle_menu)
		h.jump_pressed.connect(jump)
		hands.append(h)
	body = CharacterBody3D.new()
	body.motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	body.collision_layer = 0
	body.collision_mask = Kit.LAYER_STRUCTURE | Kit.LAYER_BLOCKER
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.2
	cap.height = 1.2
	cs.shape = cap
	cs.position.y = 1.0
	body.add_child(cs)
	add_child(body)


func _build_games() -> void:
	var a: Array = mansion.anchors["air_hockey"]
	var ah := AirHockey.new()
	ah.main = self
	ah.position = a[0]
	ah.rotation.y = a[1]
	add_child(ah)
	modules["ah"] = ah
	a = mansion.anchors["connect_four"]
	var c4 := ConnectFour.new()
	c4.main = self
	c4.position = a[0]
	c4.rotation.y = a[1]
	add_child(c4)
	modules["c4"] = c4
	var bb := Basketball.new()
	bb.main = self
	add_child(bb)
	bb.setup(mansion.anchors["hoop"], mansion.anchors["ball_rack"])
	modules["bb"] = bb
	var gy := Gym.new()
	gy.main = self
	add_child(gy)
	modules["gy"] = gy
	gy.setup(mansion.anchors["scoreboard"], mansion.anchors["scorer_table"], mansion.anchors["gravity_panel"])
	a = mansion.anchors["jukebox"]
	var jb := Jukebox.new()
	jb.main = self
	jb.position = a[0]
	jb.rotation.y = a[1]
	add_child(jb)
	modules["jb"] = jb
	for k: String in ["speaker_l", "speaker_r"]:
		jb.add_speaker(mansion.anchors[k][0], mansion.anchors[k][1], Jukebox.PATIO)
	for i in 4:
		a = mansion.anchors["speaker_yard_%d" % i]
		jb.add_ground_speaker(a[0], a[1], Jukebox.YARD)
	# The one by the steps down from the patio: its volume shows as you pass.
	a = mansion.anchors["speaker_yard_gate"]
	jb.add_ground_speaker(a[0], a[1], Jukebox.YARD, 2.6)
	for k: String in ["speaker_mantel_l", "speaker_mantel_r"]:
		jb.add_shelf_speaker(mansion.anchors[k][0], mansion.anchors[k][1], Jukebox.LOUNGE)
	a = mansion.anchors["mantel_volume"]
	jb.add_zone_popup(a[0], a[1], Jukebox.LOUNGE)
	jb.add_ceiling_speakers(range(4).map(func(i: int) -> Vector3: return mansion.anchors["ceiling_speaker_%d" % i][0]), Jukebox.GAMES)
	a = mansion.anchors["games_volume"]
	jb.add_zone_plate(a[0], a[1], Jukebox.GAMES, "GAMES ROOM SPEAKERS")
	# The secret room's, dark to match its ceiling; a short reach, so the lounge hears little of
	# them through the wall.
	jb.add_ceiling_speakers(range(4).map(func(i: int) -> Vector3: return mansion.anchors["secret_speaker_%d" % i][0]),
		Jukebox.LOUNGE, Kit.VIS_SECRET, Color(0.27, 0.235, 0.205), 2.5, 9.0)
	var sy := Skies.new()
	sy.main = self
	add_child(sy)
	modules["sky"] = sy
	sy.setup(mansion.anchors["sky_panel"], sun)
	sy.add_wall_panel(mansion.anchors["sky_panel_upstairs"], Kit.VIS_UPPER)
	var fu := Furniture.new()
	fu.main = self
	add_child(fu)
	fu.setup(mansion.chairs)
	modules["fu"] = fu
	var pr := Props.new()
	pr.main = self
	add_child(pr)
	pr.setup(mansion.anchors)
	modules["pr"] = pr
	# The backyard games on the lawn (cornhole's boards and bags are the props').
	var lg := LawnGames.new()
	lg.main = self
	add_child(lg)
	lg.setup(pr)
	modules["lg"] = lg
	# The arcade (the ball games add their balls and blasters to the props, so after them).
	var sk := SkeeBall.new()
	sk.main = self
	add_child(sk)
	modules["sk"] = sk
	sk.setup([mansion.anchors["skee_1"], mansion.anchors["skee_2"]])
	var hs := Hoops.new()
	hs.main = self
	add_child(hs)
	modules["hs"] = hs
	hs.setup(mansion.anchors["hoops"])
	var sg := Gallery.new()
	sg.main = self
	add_child(sg)
	modules["sg"] = sg
	sg.setup(mansion.anchors["gallery"])
	for e: Array in [["pb", Pinball, "pinball"], ["mz", Maze, "maze"], ["rc", Racer, "racer"]]:
		var m: Node3D = (e[1] as GDScript).new()
		m.set("main", self)
		a = mansion.anchors[e[2]]
		m.position = a[0]
		m.rotation.y = a[1]
		add_child(m)
		modules[e[0]] = m
	var bt := Bartender.new()
	bt.main = self
	add_child(bt)
	modules["bt"] = bt
	bt.setup(mansion.anchors["bartender"])
	var ht := HotTub.new()
	ht.main = self
	add_child(ht)
	modules["ht"] = ht
	ht.setup(mansion.anchors["hot_tub"])
	for xf: Transform3D in ht.beer_homes():
		pr.add_prop("beer", xf)   # beers on the tub's lip
	for bx: Array in ht.box_homes():
		pr.add_prop("box", bx[0], bx[1])   # cardboard boxes hiding the GUESTS button
	for xf: Transform3D in ht.keg_homes():
		pr.add_prop("keg", xf)   # a keg by the boxes, one in the bar pit
	# The swim-up bar's bartender: the same behaviour as the arcade's, in the tub's bar pit.
	var bt2 := Bartender.new()
	bt2.main = self
	add_child(bt2)
	modules["bt2"] = bt2
	bt2.setup(ht.bar_anchor(), ht.bar_config())
	# The secret room's bookshelf door, and its book (a prop, standing on the door's shelf).
	var sr := SecretRoom.new()
	sr.main = self
	add_child(sr)
	modules["sr"] = sr
	sr.setup(mansion.anchors["secret_shelf"], pr)
	sr.set_book(pr.add_prop("book", sr.book_home(), sr.book_size()))
	# The hookah on the balcony over the patio door.
	var hk := Hookah.new()
	hk.main = self
	add_child(hk)
	modules["hk"] = hk
	hk.setup(mansion.anchors["hookah"])
	# Splashes in the pool (jumping in is _vertical's; its floor and ladder are Mansion.pool_floor).
	var pl := Pool.new()
	pl.main = self
	add_child(pl)
	modules["pl"] = pl


## Lamps indoors light only indoor things (Kit.VIS_INDOOR) and lights outdoors only outdoor
## things, as the sun already does. Lights cast no shadows, so before this a lamp in the hall lit
## the patio's floor and the balcony through the back wall, and the Quest paid for every such
## pair: each mesh runs its fragment shader once per light in reach (at most 8 on the mobile
## renderer; the big merged floors had up to 23 in reach). This halves the lit area times lights
## (desktop census: 1.68M to 0.77M m²) and leaves the screenshots as they were but for that faint
## leak. Things on both layers (hands, props, fires: VIS_ALL) still take both. Lights already
## kept to one layer (the gym's, the secret room's, upstairs, the swim-up bar's fill) are left
## as they are. Run after everything that makes lights at startup is built.
##
## Then the rooms (_room_layers): a lamp in one of the ground floor's rooms lights that room's own
## layer and VIS_INDOOR (what spans rooms, or moves: props, hands, things made later), not the
## other rooms' layers; a lamp anywhere else indoors lights every room's, as before; and one
## outdoors lights none of them. So the hall's chandelier no longer lights the gym's side of its
## wall, nor the floor just through a doorway.
func _split_lights() -> void:
	for l: Node in find_children("*", "Light3D", true, false):
		var o := l as Light3D
		if o is DirectionalLight3D:
			continue
		var both := Kit.VIS_INDOOR | Kit.VIS_OUTDOOR
		var room: String = mansion.room_at(o.global_position)
		if (o.light_cull_mask & both) == both:
			var outdoors := room in ["Patio", "Lawn", "the grounds"]
			o.light_cull_mask &= ~(Kit.VIS_INDOOR if outdoors else Kit.VIS_OUTDOOR)
		if o.light_cull_mask & Kit.VIS_INDOOR == 0:
			o.light_cull_mask &= ~Kit.VIS_ROOMS
		elif ROOM_LAYERS.has(room):
			o.light_cull_mask = (o.light_cull_mask & ~Kit.VIS_ROOMS) | int(ROOM_LAYERS[room])
		else:
			o.light_cull_mask |= Kit.VIS_ROOMS


## The ground floor's rooms (mansion.rooms) and their layers.
const ROOM_LAYERS := {"Grand Hall": Kit.VIS_HALL, "Game Room": Kit.VIS_GAMES, "Gym": Kit.VIS_GYM,
	"Lounge": Kit.VIS_LOUNGE}


## Gives each visual of the mansion and the modules that stands inside one of the ground floor's
## rooms, touching no other room's floor plan, that room's layer in place of VIS_INDOOR, so only
## its own lamps light it (see _split_lights). Things you can pick up are left out (they move from
## room to room), and so is anything made later. Run once, before room_cull.setup saves layers.
func _room_layers() -> void:
	var stack: Array[Node] = [mansion]
	for k: String in modules:
		stack.append(modules[k])
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n.is_in_group("grabbable"):
			continue
		stack.append_array(n.get_children())
		var vi := n as GeometryInstance3D
		if vi == null or vi.layers & Kit.VIS_INDOOR == 0:
			continue
		var box := vi.global_transform * vi.get_aabb()
		var foot := Rect2(box.position.x, box.position.z, box.size.x, box.size.z)
		var home := ""
		for rn: String in mansion.rooms:
			if (mansion.rooms[rn] as Rect2).intersects(foot):
				if home != "":
					home = ""   # in two rooms: lit by both, as before
					break
				home = rn
		if ROOM_LAYERS.has(home):
			vi.layers = (vi.layers & ~Kit.VIS_INDOOR) | int(ROOM_LAYERS[home])


func _request_mic() -> void:
	if "android.permission.RECORD_AUDIO" in OS.get_granted_permissions():
		voice.start()
		return
	get_tree().on_request_permissions_result.connect(func(permission: String, granted: bool) -> void:
		if permission.ends_with("RECORD_AUDIO") and granted:
			voice.start())
	OS.request_permission("android.permission.RECORD_AUDIO")


# ---------------------------------------------------------------- moving around

func _physics_process(delta: float) -> void:
	# Start in the Grand Hall (or local.env's SPAWN) once the headset is tracking (or after a few
	# seconds regardless).
	var tracking := not xr or camera.transform != Transform3D.IDENTITY
	if xr and tracking and not _height_checked:
		_height_checked = true
		_check_height()
	if not _spawned:
		_spawn_in -= 1
		if _spawn_in <= 0 and (tracking or Time.get_ticks_msec() > 8000):
			_spawned = true
			_first_spawn()
	_locomotion(delta)
	_vertical(delta)
	_pool_gate(Vector2(body.global_position.x, body.global_position.z))
	_pose_in -= delta
	if _pose_in <= 0.0 and has_friends():
		_pose_in = 1.0 / POSE_HZ
		_send_pose()


## Hands drive the inputs: in the headset, or a bare hand tracked (tests feed one in).
func hand_input() -> bool:
	return xr or hands[0].hand_tracked or hands[1].hand_tracked


## Read the thumbsticks (x right, y up), or arrow keys / WASD on the laptop: for arcade
## machines that take over the sticks while you play them.
func stick(i: int) -> Vector2:
	if hand_input():
		return hands[i].stick_value()
	if test_mode:
		return Vector2.ZERO
	return Vector2(float(Input.is_physical_key_pressed(KEY_RIGHT) or Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_LEFT) or Input.is_physical_key_pressed(KEY_A)),
		float(Input.is_physical_key_pressed(KEY_UP) or Input.is_physical_key_pressed(KEY_W)) - float(Input.is_physical_key_pressed(KEY_DOWN) or Input.is_physical_key_pressed(KEY_S)))


## The trigger (0..1) of hand i, or space / shift on the laptop.
func trigger(i: int) -> float:
	if hand_input():
		return hands[i].trigger_value()
	if test_mode:
		return 0.0
	return float(Input.is_physical_key_pressed(KEY_SHIFT if i == 0 else KEY_SPACE))


func _locomotion(delta: float) -> void:
	var stick := Vector2.ZERO
	var turn := 0.0
	_stride = 0.0
	if controls_captured != null and is_instance_valid(controls_captured):
		_body_snap = true
		return
	if hand_input():
		stick = hands[0].stick_value()
		turn = hands[1].stick_value().x
	elif not test_mode:
		stick = Vector2(float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
			float(Input.is_physical_key_pressed(KEY_W)) - float(Input.is_physical_key_pressed(KEY_S)))
		turn = float(Input.is_physical_key_pressed(KEY_E)) - float(Input.is_physical_key_pressed(KEY_Q))
	if climbing():
		stick = Vector2.ZERO   # on a ladder your hands move you (and a turn would wrench them off it)
		turn = 0.0
	if snap_turn and xr:
		if absf(turn) > 0.7 and _turn_ready:
			_turn(-signf(turn) * SNAP_ANGLE)
			_turn_ready = false
		elif absf(turn) < 0.3:
			_turn_ready = true
	elif absf(turn) > 0.2:
		_turn(-turn * 2.0 * delta)

	var b := camera.global_transform.basis
	var fwd := -b.z
	fwd.y = 0.0
	if fwd.length_squared() < 0.0001:
		fwd = b.y   # looking straight down: "up" on screen is forward
		fwd.y = 0.0
	fwd = fwd.normalized()
	var right := Vector3(-fwd.z, 0, fwd.x)
	if stick.length() < 0.15:
		stick = Vector2.ZERO
	var move: Vector3 = (fwd * stick.y + right * stick.x).limit_length(1.0) * float(SPEEDS[speed_index])

	# The body follows the head on the floor; walls stop it, and the world is shifted back by
	# however much it was stopped, so you can't walk (or lean) through walls.
	var cam := camera.global_position
	var target := Vector3(cam.x, floor_level - _drop, cam.z)
	if _body_snap or body.global_position.distance_to(target) > 1.0:
		body.global_position = target
		_body_snap = false
	var before := body.global_position
	body.velocity = (target - body.global_position) / delta + move
	body.velocity.y = 0.0
	body.move_and_slide()
	var after := body.global_position
	_stride = Vector2(after.x - before.x, after.z - before.z).length()
	after.y = floor_level - _drop
	body.global_position = after
	origin.global_position += Vector3(after.x - cam.x, 0.0, after.z - cam.z)


## A or X (Space on the laptop): jump, if you're standing on something (or only just stepped
## off it). Not while an arcade machine has the controls.
func jump() -> void:
	if controls_captured != null and is_instance_valid(controls_captured):
		return
	if _coyote <= 0.0 or _in_pool():
		return   # in the pool you climb out by its ladder
	_airborne = true
	_coyote = 0.0
	var board := _board_under(floor_level)
	_vy = sqrt(2.0 * GRAVITY * (BOUNCE_HEIGHT if board >= 0 else JUMP_HEIGHT))
	if board >= 0 and modules.has("pl"):
		modules["pl"].bounce(board, 1.0)   # it springs you up: higher, with a boing


## The diving board your feet are on (at height feet), or -1.
func _board_under(feet: float) -> int:
	var bp := body.global_position
	return DiveTower.Springboards.at(Vector2(bp.x, bp.z), feet)


## Whether you're in the air (jumping or falling).
func airborne() -> bool:
	return _airborne


## Your feet each tick. On the floor they follow it: the stairs' ramp, the hot tub's steps, the
## top of the bar you're on. If it drops away (you walk off the bar or over the balcony's
## railing) or you jump, you're in the air: gravity takes you down onto whatever is below you
## then. The arc is worked out exactly for the tick's length, so a jump is as high at 72 Hz as
## at 120. Landing just stops the fall: nothing moves your head that you didn't move.
func _vertical(delta: float) -> void:
	if climbing():
		_climb_move()
		return
	var bp := body.global_position
	var p := Vector2(bp.x, bp.z)
	var base := _base_floor(p, floor_level)
	var water := Mansion.POOL.has_point(p)
	var fl := _float_feet() if water else -INF   # in deep water you tread water there
	if not _airborne:
		# Up to a 45° slope (a lounger's backrest) the feet find what's under them, however fast you move.
		var s := maxf(_support(p, floor_level, base, 0.05 + minf(_stride, 0.15)), fl)
		if s >= floor_level - STEP_DOWN:
			_coyote = COYOTE
			_set_floor(s)
			return
		_airborne = true   # stepped off an edge
		_vy = 0.0
	_coyote -= delta
	var v0 := _vy
	var swimming := water and floor_level < Mansion.WATER_Y
	_vy = _water_v(v0, fl, delta) if swimming else maxf(_vy - GRAVITY * delta, -MAX_FALL)
	var dy := (v0 + _vy) * 0.5 * delta
	if dy > 0.0:
		var room := _head_room(dy)
		if room < dy:
			dy = maxf(room, 0.0)
			_vy = minf(_vy, 0.0)
	var f := floor_level + dy
	# From the feet's old height down: whatever they went past this tick is under them.
	var s := _support(p, floor_level, base)
	if f <= s:
		f = s
		var board := _board_under(s) if _vy <= 0.0 and v0 < -1.5 else -1
		if board >= 0 and modules.has("pl"):
			modules["pl"].bounce(board, clampf(-v0 / 8.0, 0.0, 1.0))
		if board >= 0 and -v0 * REBOUND > MIN_REBOUND:
			_vy = -v0 * REBOUND   # a diving board throws you back up
		elif _vy <= 0.0:
			_airborne = false
			_vy = 0.0
			_coyote = COYOTE
	elif swimming and _vy >= 0.0 and f >= fl:
		f = fl   # back up at the surface: treading water
		_airborne = false
		_vy = 0.0
		_coyote = COYOTE
	if floor_level > Mansion.WATER_Y and f <= Mansion.WATER_Y and Mansion.POOL.has_point(p) and modules.has("pl"):
		modules["pl"].enter(Vector3(p.x, Mansion.WATER_Y, p.y), -v0)   # in you go: splash
	_set_floor(f)


## The floor at p (x, z) for feet at `cur`: the ground, the stairs' ramp or upstairs
## (Upstairs.floor_at), lowered by the hot tub's floor where it has one.
func _base_floor(p: Vector2, cur: float) -> float:
	_drop = modules["ht"].floor_drop(Vector3(p.x, 0.0, p.y)) if modules.has("ht") else 0.0
	return Upstairs.floor_at(p, cur) + _drop + Mansion.pool_floor(p)


## Your vertical speed in the pool's water after a tick, from v: going down, the water slows you
## (more the faster you go) and, once you're under, lifts you; going up (or stopped), you float
## to the surface (feet at fl), slowing as you get there.
func _water_v(v: float, fl: float, delta: float) -> float:
	if v < 0.0:
		v = minf(v + WATER_DRAG * v * v * delta, 0.0)
		if floor_level < fl:
			v += BUOYANCY * delta
		return v
	var gap := fl - floor_level   # (never slower than 0.15 m/s, so it gets there)
	return move_toward(v, signf(gap) * clampf(absf(gap) * 2.0, 0.15, RISE), BUOYANCY * delta)


## Where your feet are treading water: your eyes FLOAT_EYES over it, however tall you are (or
## however you crouch). Below the pool's floor (the shallow end) you stand on the floor instead.
func _float_feet() -> float:
	return Mansion.WATER_Y + FLOAT_EYES - (camera.global_position.y - floor_level)


# ---------------------------------------------------------------- climbing ladders

## A hand took hold of a ladder (DiveTower.Ladder.on_grab): it holds you up, and moving it
## moves you the other way (pull down to climb). The last hand to take hold pulls.
func climb_grab(hand: Node, ladder: Node) -> bool:
	var i := _climb_index(hand)
	if i >= 0:
		_climb.remove_at(i)
	_climb.append([hand, ladder])
	_climb_anchor = hand.grab_point()
	_airborne = false
	_vy = 0.0
	_coyote = 0.0
	return true


## A hand let go of its ladder: the other one (if it holds on) pulls from where it is; with
## neither, near the top you step onto it, anywhere else you fall.
func climb_release(hand: Node) -> void:
	var i := _climb_index(hand)
	if i < 0:
		return
	var ladder: Node = _climb[i][1]
	var pulling := i == _climb.size() - 1
	_climb.remove_at(i)
	if not _climb.is_empty():
		if pulling:
			_climb_anchor = _climb[-1][0].grab_point()
		return
	var bp := body.global_position
	var land: Vector3 = ladder.landing
	if floor_level > ladder.top - MANTLE and Vector2(bp.x, bp.z).distance_to(Vector2(land.x, land.z)) < 1.3:
		origin.global_position += Vector3(land.x - bp.x, 0.0, land.z - bp.z)   # over the top and onto it
		_body_snap = true
		_set_floor(ladder.top)
		_coyote = COYOTE
		return
	_airborne = true   # down you go (at once onto what's under your feet, if anything)
	_vy = 0.0


## Whether a hand holds you on a ladder.
func climbing() -> bool:
	return not _climb.is_empty()


func _climb_index(hand: Node) -> int:
	for i in _climb.size():
		if _climb[i][0] == hand:
			return i
	return -1


## Each tick on a ladder: the world moves so the pulling hand stays where it took hold (you
## move, not it). Your feet stop at a floor (the ground, the deck): pushing on down there, the
## hand slides up the rail instead.
func _climb_move() -> void:
	var h: Node = _climb[-1][0]
	if not is_instance_valid(h):
		_climb.clear()
		_airborne = true
		return
	var d: Vector3 = (_climb_anchor - (h.grab_point() as Vector3)).limit_length(CLIMB_STEP)
	origin.global_position += Vector3(d.x, 0.0, d.z)
	var bp := body.global_position
	var p := Vector2(bp.x + d.x, bp.z + d.z)
	var want := floor_level + d.y
	var f := maxf(want, _support(p, maxf(want, floor_level), _base_floor(p, floor_level)))
	_climb_anchor.y -= want - f
	_set_floor(f)


## Whether your feet are in the pool's water (at p, or where the body is).
func _in_pool(p := Vector2(INF, INF)) -> bool:
	if p.x == INF:
		p = Vector2(body.global_position.x, body.global_position.z)
	return floor_level < Mansion.WATER_Y and Mansion.POOL.has_point(p)


## The wall round the pool (Mansion.pool_blocker) stops you walking in, but not jumping in, nor
## walking about in it or up its ladder and out: it's on only while you're on your feet out of
## the pool and clear of it (body at p), so it never shoves you.
func _pool_gate(p: Vector2) -> void:
	if mansion == null or mansion.pool_blocker == null:
		return
	var clear := not Mansion.POOL.grow(Mansion.POOL_EDGE + 0.195).has_point(p)   # the body's 0.2 m round, less a little
	var on := clear and not _airborne and floor_level > -0.02
	mansion.pool_blocker.collision_layer = Kit.LAYER_BLOCKER if on else 0


## The highest thing to stand on at p, at or below feet at `feet` (up to `reach` above, so you
## stay on what you're standing on, up a slope too), down to the floor `base`: the floor, or a top
## made to stand on (Kit.LAYER_STAND: the bars, tables, loungers, cornhole boards, the balcony's
## railing). Only those: the
## structure layer has invisible blockers whose tops are nothing to land on (the facade's are
## 4 m high, inside its columns). The body walks through furniture, so standing inside a bar
## the ray starts inside its top and misses it.
func _support(p: Vector2, feet: float, base: float, reach := 0.05) -> float:
	var from := feet + reach
	if from <= base:
		return base
	var q := PhysicsRayQueryParameters3D.create(Vector3(p.x, from, p.y), Vector3(p.x, base, p.y), Kit.LAYER_STAND)
	var hit := body.get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty() or (hit["normal"] as Vector3).y < 0.7:
		return base
	return maxf(base, (hit["position"] as Vector3).y)


## How far (up to dy) your head can rise before the eyes come within HEAD_ROOM of what's above
## them: a ceiling, the turn of the spiral stair overhead, an umbrella.
func _head_room(dy: float) -> float:
	var eye := camera.global_position
	var q := PhysicsRayQueryParameters3D.create(eye, eye + Vector3(0, dy + HEAD_ROOM, 0), Kit.LAYER_STRUCTURE | Kit.LAYER_FURNITURE)
	var hit := body.get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return dy
	return (hit["position"] as Vector3).y - eye.y - HEAD_ROOM


func _turn(angle: float) -> void:
	var pivot := camera.global_position
	var t := origin.global_transform
	t.origin -= pivot
	t = Transform3D(Basis(Vector3.UP, angle), Vector3.ZERO) * t
	t.origin += pivot
	origin.global_transform = t


func _unhandled_input(event: InputEvent) -> void:
	if xr or test_mode:
		return
	# Desktop mode: click to capture the mouse, Esc to release, M for the menu, Space to jump.
	if event is InputEventMouseButton and event.pressed:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event is InputEventKey and event.pressed and event.physical_keycode == KEY_ESCAPE:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventKey and event.pressed and event.physical_keycode == KEY_M:
		toggle_menu()
	elif event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_SPACE:
		jump()
	elif event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_turn(-event.relative.x * 0.003)
		_pitch = clampf(_pitch - event.relative.y * 0.003, -1.4, 1.4)
		camera.rotation.x = _pitch


## Stands you at a spot facing `yaw` (0 = north / -z).
func place_at(pos: Vector3, yaw: float) -> void:
	var f := -camera.global_transform.basis.z
	var cam_yaw := atan2(-f.x, -f.z)
	_turn(yaw - cam_yaw)
	var cam := camera.global_position
	origin.global_position += Vector3(pos.x - cam.x, 0.0, pos.z - cam.z)
	_body_snap = true
	_airborne = false
	_vy = 0.0
	_coyote = COYOTE
	_climb.clear()   # off any ladder (a hand still closed on it lets go of nothing)
	# pos.y: about how high to stand: 0 for the ground (or the hot tub's floor there); upstairs
	# or on the stairs, the floor nearest that; on a bar or a table, its top.
	var p := Vector2(pos.x, pos.z)
	var base := _base_floor(p, pos.y)
	_set_floor(_support(p, maxf(pos.y, base), base))
	_pool_gate(p)


## Stands your feet at height f: the world shifts down by the change, the body goes up.
func _set_floor(f: float) -> void:
	if f != floor_level:
		origin.position.y += f - floor_level
		floor_level = f
	body.global_position.y = f - _drop


func travel(room: String) -> void:
	var sp: Array = mansion.spawns.get(room, mansion.spawns["Grand Hall"])
	if room == "Hot Tub" and modules.has("ht"):
		sp = modules["ht"].travel_spot()
	place_at(sp[0], sp[1])
	menu.close()


## Where you first appear: local.env's SPAWN if it names a spot (_spawn_spot), else the Grand Hall.
func _first_spawn() -> void:
	var want := str(local_env.get("SPAWN", "")).strip_edges()
	var sp := _spawn_spot(want) if want != "" else []
	if sp.is_empty():
		if want != "":
			push_warning("local.env: SPAWN=%s isn't a room, a --shots view or x,z[,yaw] / x,y,z,yaw: the Grand Hall instead" % want)
		travel("Grand Hall")
		return
	print("local.env: spawning at %s (%s, yaw %.2f)" % [want, sp[0], sp[1]])
	place_at(sp[0], sp[1])


## [spot, yaw] for a name or coordinates, or [] if it's neither. Takes, case and spaces aside
## ("hot tub" = "Hot_Tub"): a travel room (Grand Hall, Game Room, Gym, Lounge, Patio, Hot Tub),
## then a --shots view (shot_views: hot_tub_in, secret_room, upper_hall, balcony...), or
## numbers: "x, z", "x, z, yaw" or "x, y, z, yaw", yaw in degrees (0 faces north / -z, 90 west)
## and y the floor's height (6.2 upstairs).
func _spawn_spot(want: String) -> Array:
	var key := want.to_lower().replace(" ", "_").replace("-", "_")
	for room: String in mansion.spawns.keys() + ["Hot Tub"]:
		if room.to_lower().replace(" ", "_") == key:
			if room == "Hot Tub":
				return modules["ht"].travel_spot() if modules.has("ht") else []
			return mansion.spawns[room]
	for v: Array in shot_views():
		if v[0] == key:
			return [v[1], v[2]]
	var nums: Array[float] = []
	for part in want.split(","):
		if not part.strip_edges().is_valid_float():
			return []
		nums.append(part.strip_edges().to_float())
	match nums.size():
		2:
			return [Vector3(nums[0], 0, nums[1]), 0.0]
		3:
			return [Vector3(nums[0], 0, nums[1]), deg_to_rad(nums[2])]
		4:
			return [Vector3(nums[0], nums[1], nums[2]), deg_to_rad(nums[3])]
	return []


## KEY=value lines (# comments, blank lines, optional quotes) from a file; {} if there's none.
static func read_env(path: String) -> Dictionary:
	var out := {}
	if not FileAccess.file_exists(path):
		return out
	for line in FileAccess.get_file_as_string(path).split("\n"):
		line = line.strip_edges()
		if line == "" or line.begins_with("#") or not line.contains("="):
			continue
		var k := line.get_slice("=", 0).strip_edges().to_upper()
		var v := line.substr(line.find("=") + 1).strip_edges()
		if v.length() >= 2 and v[0] == v[-1] and v[0] in ["\"", "'"]:
			v = v.substr(1, v.length() - 2)
		elif v.contains(" #"):
			v = v.get_slice(" #", 0).strip_edges()
		out[k] = v
	return out


func travel_to_friend() -> void:
	if avatars.is_empty():
		return
	var av: Node = avatars.values()[0]
	var their: Vector3 = av.head_position()
	# The floor they're on (upstairs, or part way up the stairs).
	var fl := Upstairs.floor_at(Vector2(their.x, their.z), maxf(their.y - STANDING_EYE, 0.0))
	var space := get_world_3d().direct_space_state
	var f := -(av.head.global_transform.basis.z as Vector3)
	f.y = 0.0
	var face_yaw := atan2(-f.x, -f.z) if f.length_squared() > 0.001 else 0.0
	# Try spots round them, starting in front of their face, that a wall doesn't separate.
	for i in 8:
		var a := face_yaw + i * TAU / 8.0
		var spot := their + Vector3(-sin(a), 0.0, -cos(a)) * 1.2
		spot.y = fl + 0.6   # under the balcony's railing (0.84 m)
		var from := Vector3(their.x, fl + 0.6, their.z)
		var q := PhysicsRayQueryParameters3D.create(from, spot + (spot - from).normalized() * 0.3, Kit.LAYER_STRUCTURE)
		if space.intersect_ray(q).is_empty():
			var look := their - spot
			place_at(Vector3(spot.x, fl, spot.z), atan2(-look.x, -look.z))
			menu.close()
			return
	place_at(Vector3(their.x, fl, their.z + 0.8), 0.0)
	menu.close()


func friends_whereabouts() -> String:
	if avatars.is_empty():
		return "No friends here yet."
	var parts := PackedStringArray()
	for s: int in avatars:
		var av: Node = avatars[s]
		parts.append("%s is in the %s" % [av.display_name, mansion.room_at(av.head_position())])
	return ", ".join(parts)


func toggle_menu() -> void:
	if menu.visible:
		menu.close()
	else:
		menu.open_at(camera.global_transform)


## Opens (in front of you, shutting the menu) or shuts the big Tune panel of the rows sent to
## panel (tune.use_panel, tune_panel.gd), made the first time.
func toggle_tune_panel(panel: String, title := "") -> void:
	var p: TunePanel = tune_panels.get(panel)
	if p != null and p.visible:
		p.close()
		return
	if p == null:
		p = TunePanel.new()
		p.main = self
		p.panel = panel
		p.title = title
		add_child(p)
		tune_panels[panel] = p
	menu.close()
	p.open_at(camera.global_transform)


## A short message floating in front of you for a few seconds.
func notify(text: String) -> void:
	if _notice == null:
		return
	_notice.text = text
	_notice_until = Time.get_ticks_msec() / 1000.0 + 3.0
	print("Notice: ", text)


func _process(delta: float) -> void:
	if _notice and _notice.text != "" and Time.get_ticks_msec() / 1000.0 > _notice_until:
		_notice.text = ""
	# Diagnostics in the log (adb logcat -s godot) every 2 s.
	_stats_in -= delta
	if _stats_in <= 0.0:
		_stats_in = 2.0
		var rt: Vector2i = perf.render_target() if perf else Vector2i.ZERO
		print("Stats: fps %d, draw calls %d, objects %d, culled %d, render %dx%d x%.2f (dynres %s), head (tracking) %s, cam %s, origin %s, room %s, spawned %s" % [
			Engine.get_frames_per_second(),
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
			Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
			room_cull.hidden_count if room_cull else 0,
			rt.x, rt.y, get_viewport().scaling_3d_scale, "on" if PerfOverlay.dynamic_resolution() else "off",
			camera.position.snapped(Vector3.ONE * 0.01),
			camera.global_position.snapped(Vector3.ONE * 0.01), origin.global_position.snapped(Vector3.ONE * 0.01),
			mansion.room_at(camera.global_position), _spawned])


var _stats_in := 2.0
## An arcade machine playing with the sticks: walking and turning pause until it lets go.
var controls_captured: Node = null
var _shot_only := ""


# ---------------------------------------------------------------- grabbing

func try_grab(hand: Node) -> void:
	var p: Vector3 = hand.grab_point()
	var best: Node = null
	var best_d := 0.16
	for g in get_tree().get_nodes_in_group("grabbable"):
		if not is_ancestor_of(g):
			continue
		var d: float = g.grab_distance(p)
		if d < best_d:
			best = g
			best_d = d
	if best and best.on_grab(hand):
		hand.held = best
		hand.buzz(0.4, 0.05)
	elif best == null and range_grab and hand.has_method("range_grab"):
		# Settings > Range grab: nothing in reach, so what the hand aims at flies to it.
		hand.range_grab()


## What Range grab may pick up: grabbables with `range_grab` true (props, basketballs, Connect
## Four discs: free things, not the menu's bar, ladders, chairs, doors, mallets or hoses). A new
## list each call: hands call it once as they start aiming, never every tick.
func range_grabbables() -> Array:
	var out := []
	for g in get_tree().get_nodes_in_group("grabbable"):
		if g.get("range_grab") == true and is_ancestor_of(g):
			out.append(g)
	return out


func release(hand: Node) -> void:
	var g: Node = hand.held
	hand.held = null
	if g:
		g.on_release(hand)


# ---------------------------------------------------------------- profile and settings

func set_profile(n: String, c: int) -> void:
	player_name = n.strip_edges().left(14) if n.strip_edges() != "" else "Guest"
	color_index = clampi(c, 0, colors.size() - 1)
	for h: Node in hands:
		h.set_color(colors[color_index])
	save_settings()
	_send_hello()
	if menu:
		menu.refresh()


func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_FILE) != OK:
		return
	player_name = str(cfg.get_value("player", "name", player_name))
	color_index = int(cfg.get_value("player", "color", color_index))
	room_code = str(cfg.get_value("net", "room", room_code))
	server = str(cfg.get_value("net", "server", server))
	client_id = str(cfg.get_value("net", "id", client_id))
	snap_turn = bool(cfg.get_value("comfort", "snap_turn", snap_turn))
	speed_index = clampi(int(cfg.get_value("comfort", "speed", speed_index)), 0, SPEEDS.size() - 1)
	hand_moving = bool(cfg.get_value("comfort", "hand_moving", hand_moving))
	hand_menu = bool(cfg.get_value("comfort", "hand_menu", hand_menu))
	range_grab = bool(cfg.get_value("comfort", "range_grab", range_grab))
	passthrough = bool(cfg.get_value("view", "passthrough", passthrough))
	_muted_on_load = bool(cfg.get_value("voice", "muted", false))
	perf_monitor = bool(cfg.get_value("debug", "perf_monitor", false))
	if cfg.has_section("debug"):
		for k: String in cfg.get_section_keys("debug"):
			_debug_saved[k] = cfg.get_value("debug", k)


func save_settings() -> void:
	if test_mode:
		return
	var cfg := ConfigFile.new()
	cfg.set_value("player", "name", player_name)
	cfg.set_value("player", "color", color_index)
	cfg.set_value("net", "room", room_code)
	cfg.set_value("net", "server", server)
	cfg.set_value("net", "id", client_id)
	cfg.set_value("comfort", "snap_turn", snap_turn)
	cfg.set_value("comfort", "speed", speed_index)
	cfg.set_value("comfort", "hand_moving", hand_moving)
	cfg.set_value("comfort", "hand_menu", hand_menu)
	cfg.set_value("comfort", "range_grab", range_grab)
	cfg.set_value("view", "passthrough", passthrough)
	cfg.set_value("voice", "muted", voice.muted if voice else _muted_on_load)
	cfg.set_value("debug", "perf_monitor", perf_monitor)
	var sw: Dictionary = debug.on if debug else _debug_saved
	for k: String in sw:
		if k != "perf_monitor":
			cfg.set_value("debug", k, sw[k])
	# Only a level picked on the Debug page, so a headset that never changed it follows the
	# project's (it was saved every time as "msaa_level", which kept 4x after the project's went
	# to 2x; that key is now ignored).
	# (Before the Debug page exists, the loop above wrote back what was read.)
	if debug and debug.msaa != debug.msaa_default:
		cfg.set_value("debug", "msaa_choice", debug.msaa)
	if cfg.has_section_key("debug", "msaa_level"):
		cfg.erase_section_key("debug", "msaa_level")
	cfg.save(SETTINGS_FILE)


## The Debug page's Performance Monitor switch.
func set_perf_monitor(on: bool) -> void:
	perf_monitor = on
	if perf:
		perf.set_on(on)
	save_settings()


# ---------------------------------------------------------------- network

## This player's id in shared state: the relay slot, or 0 when playing solo.
func me() -> int:
	return my_slot if my_slot >= 0 else 0


func has_friends() -> bool:
	return my_slot >= 0 and not avatars.is_empty()


## The player whose headset referees shared things: the lowest slot in the room.
func host_slot() -> int:
	var h := me()
	for s: int in avatars:
		h = mini(h, s)
	return h


func is_host() -> bool:
	return host_slot() == me()


func name_of(slot: int) -> String:
	if slot == me():
		return player_name
	if avatars.has(slot):
		return avatars[slot].display_name
	return "Player %d" % (slot + 1)


func send(msg: Dictionary) -> void:
	if my_slot < 0:
		return
	msg["s"] = my_slot
	net.send(msg)


func join_room(code: String) -> void:
	code = code.strip_edges()
	if code.length() < 3:
		return
	room_code = code
	save_settings()
	net.open(server, code, client_id)
	notify("Joining room %s..." % code)


func leave_room() -> void:
	net.close()
	notify("Playing solo")


func _on_net_state(state: String, detail: String) -> void:
	if state != "online" and my_slot >= 0:
		_drop_everyone()
	if state == "error":
		notify("Couldn't join: %s" % detail)
	if menu:
		menu.refresh()


func _drop_everyone() -> void:
	for s: int in avatars.keys():
		_remove_avatar(s)
	var old := me()
	my_slot = -1
	for m: Node in modules.values():
		m.on_identity_changed(old, me())


func _on_welcomed(slot: int, peers: Array) -> void:
	for s: int in avatars.keys():
		_remove_avatar(s)
	var old := me()
	my_slot = slot
	for m: Node in modules.values():
		m.on_identity_changed(old, me())
	for p: int in peers:
		_add_avatar(p)
	_send_hello()
	notify("In room %s" % room_code if peers.is_empty() else "Joined room %s" % room_code)
	menu.refresh()


func _on_peer_joined(slot: int) -> void:
	_add_avatar(slot)
	_send_hello()
	if is_host():
		for m: Node in modules.values():
			var st: Dictionary = m.full_state()
			if not st.is_empty():
				send(st)
	notify("A friend joined!")
	menu.refresh()


func _on_peer_left(slot: int) -> void:
	if not avatars.has(slot):
		return
	var who: String = avatars[slot].display_name
	_remove_avatar(slot)
	for m: Node in modules.values():
		m.on_peer_left(slot)
	notify("%s left" % who)
	menu.refresh()


func _add_avatar(slot: int) -> void:
	if slot < 0 or slot == my_slot or avatars.has(slot):
		return
	var av := Avatar.new()
	av.slot = slot
	av.display_name = "Player %d" % (slot + 1)
	add_child(av)
	avatars[slot] = av
	if modules.has("bb"):
		modules["bb"].on_roster_changed()


func _remove_avatar(slot: int) -> void:
	if avatars.has(slot):
		avatars[slot].queue_free()
		avatars.erase(slot)


func _send_hello() -> void:
	send({"t": "hello", "n": player_name, "c": color_index})


func _send_pose() -> void:
	var msg := {"t": "p", "h": Kit.pack_tf(camera.global_transform)}
	if hand_input():
		var keys := ["l", "r"]
		for i in 2:
			if hands[i].is_tracked():
				msg[keys[i]] = Kit.pack_tf(hands[i].glove_transform())
			# A bare hand's fingers, bone by bone.
			var code: String = hands[i].finger_code()
			if code != "":
				msg["f" + keys[i]] = code
		msg["g"] = hands[0].curl_values() + hands[1].curl_values()
	send(msg)


func _on_received(msg: Dictionary) -> void:
	var from := int(msg.get("s", -1))
	if from < 0 or from == my_slot:
		return
	if not avatars.has(from):
		_add_avatar(from)
	var t := str(msg.get("t", ""))
	match t:
		"p":
			avatars[from].apply_pose(msg)
		"hello":
			var first: bool = avatars[from].display_name.begins_with("Player ")
			avatars[from].set_profile(str(msg.get("n", "Friend")), colors[clampi(int(msg.get("c", 0)), 0, colors.size() - 1)])
			if first:
				notify("%s is here" % avatars[from].display_name)
			if modules.has("bb"):
				modules["bb"].on_roster_changed()
			menu.refresh()
		_:
			var prefix := t.get_slice("_", 0)
			if modules.has(prefix):
				modules[prefix].handle(msg, from)


func _on_bytes(data: PackedByteArray) -> void:
	if data.size() > 4 and data[1] == 1:
		voice.receive(data)
	elif data.size() > 14 and data[1] == 2 and modules.has("jb"):
		modules["jb"].share.receive(data)


# ---------------------------------------------------------------- screenshots (desktop mode)

## The --shots views: [name, standing spot, yaw, pitch(, eye height)]. local.env's SPAWN can
## name one too (_spawn_spot).
static func shot_views() -> Array:
	return [
		["hall", Vector3(0, 0, 5.5), 0.0, -0.05],
		["hall_from_patio", Vector3(0, 0, 7.6), 0.0, -0.05],
		["hall_back", Vector3(0, 0, -4.5), PI, -0.05],
		["welcome_board", Vector3(-1.4, 0, 4.0), 0.75, -0.12],
		["doorway", Vector3(-4.6, 0, 2.2), PI / 4, 0.0],
		["game_room", Vector3(1.0, 0, -8.6), 0.25, -0.2],
		["air_hockey", Vector3(-2.6, 0, -15.2), PI, -0.45],
		["connect_four", Vector3(3.3, 0, -13.0), -PI / 2, -0.1],
		["gym", Vector3(12.0, 0, 2.5), -PI / 2 - 0.2, 0.1],
		["gym_court", Vector3(14.6, 0, 0), -PI / 2, -1.2, 6.6],
		["lounge", Vector3(-12.0, 0, 3.0), PI / 2 - 0.3, -0.1],
		["patio", Vector3(-2.0, 0, 8.8), PI - 0.2, -0.05],
		["patio_back", Vector3(-1.0, 0, 18.0), 0.2, 0.05],
		["fire_pit", Vector3(-3.0, 0, 13.2), PI * 0.75, -0.55],
		["bbq", Vector3(-3.7, 0, 18.7), PI, -0.6],
		["pool", Vector3(1.2, 0, 10.0), PI * 0.8, -0.4],
		["pool_ladder", Vector3(1.0, 0, 11.4), -2.6, -0.45],
		# Standing in the pool looking at the ladder out, a splash, and on things jumped onto.
		["pool_in", Vector3(4.5, -1.3, 13.6), PI / 2 - 0.2, -0.15],
		["pool_splash", Vector3(1.4, 0, 17.5), -0.88, -0.25],
		["on_lounger", Vector3(0.4, 0.6, 16.9), -PI / 2, -0.35],
		["on_air_hockey", Vector3(-6.5, 0.8, -12.4), 0.0, -0.5],
		["on_cornhole", Vector3(0, 0.2, 24.6), PI, -0.3],
		# The diving tower: from across the pool, its first ladder, the view down from the top,
		# on the springboard, and under water in the deep end.
		["dive_tower", Vector3(0.6, 0, 11.6), -2.62, 0.2],
		["dive_ladder", Vector3(3.0, 0, 19.7), -PI / 2, 0.25],
		["dive_top", Vector3(7.0, 6.1, 19.75), 0.0, -0.6],
		["dive_east", Vector3(3.0, 0, 9.4), -2.47, 0.35],
		["dive_walk", Vector3(9.05, 6.1, 19.6), 0.0, 0.45],
		["dive_peak", Vector3(9.4, 12.19, 16.3), PI / 2 - 0.2, -0.55],
		["dive_legs", Vector3(1.2, 0, 17.6), -1.9, 0.05],
		["dive_board", Vector3(4.8, 1.88, 18.6), 0.0, -0.35],
		["pool_under", Vector3(5.0, 0, 16.5), 0.0, 0.25],
		# The secret room: the bookshelf door shut, the book on it, the book open in your hands
		# (with a few digits typed), the door cracked open, opened, and the room inside.
		["secret_shelf", Vector3(-16.8, 0, -3.2), 0.0, 0.0],
		["secret_shelf_side", Vector3(-19.6, 0, -4.9), -1.07, -0.05],
		["secret_shelf_gap", Vector3(-17.9, 0, -6.1), -0.35, -0.1],
		["secret_book_shelf", Vector3(-16.55, 0, -5.5), 0.0, 0.0],
		["secret_book_open", Vector3(-16.55, 0, -4.2), 0.0, -0.3],
		["secret_cracked", Vector3(-14.9, 0, -4.7), 0.4, -0.05],
		["secret_cracked_side", Vector3(-14.2, 0, -5.7), 1.23, -0.1],
		["secret_open", Vector3(-16.4, 0, -3.0), 0.0, -0.05],
		["secret_room", Vector3(-17.0, 0, -7.9), 0.15, -0.05],
		["secret_room_back", Vector3(-17.5, 0, -15.8), PI, -0.05],
		["secret_guest", Vector3(-16.3, 0, -9.4), -0.28, -0.15],   # behind her glass desk (secret_desk.gd)
		["secret_guest_reach", Vector3(-16.3, 0, -9.4), -0.28, -0.08],   # hands at her chest, elbows in
		["secret_guest_panel", Vector3(-16.3, 0, -9.4), -0.28, -0.15],   # her big Tune panel (guest_poser.gd)
		["secret_desk_side", Vector3(-18.0, 0, -11.1), -0.98, -0.22],   # the desk from outside, its middle X leg
		["secret_desk_lean", Vector3(-16.4, 0, -9.3), -0.3, -0.22],   # her hands on the desk, leaning over it
		# Her desk fidgets (tests/_desk_fidgets.gd), part way in: from in front, and the elbows from her right.
		["secret_fidget_lean", Vector3(-16.6, 0, -10.3), -0.52, -0.2],
		["secret_fidget_elbows", Vector3(-17.125, 0, -12.42), -1.77, -0.25],
		["secret_fidget_lean_side", Vector3(-17.125, 0, -12.42), -1.77, -0.25],
		["secret_fidget_lean_deep", Vector3(-16.6, 0, -10.3), -0.52, -0.2],
		["secret_fidget_elbows_front", Vector3(-16.6, 0, -10.3), -0.52, -0.25],
		["secret_fidget_hops", Vector3(-16.6, 0, -10.3), -0.52, -0.15],   # at the top of her first hop
		# Her hands close up (aimed at them, zoomed in): the same views as the fidgets above.
		["secret_fidget_lean_hands", Vector3(-16.6, 0, -10.3), -0.52, -0.2],
		["secret_fidget_elbows_hands", Vector3(-16.6, 0, -10.3), -0.52, -0.25],
		["secret_fidget_chin_hands", Vector3(-17.125, 0, -12.42), -1.77, -0.25],
		["secret_fidget_side_hands", Vector3(-16.6, 0, -10.3), -0.52, -0.2],
		["secret_fidget_lean_hand_l", Vector3(-16.6, 0, -10.3), -0.52, -0.2],
		["secret_fidget_lean_hand_r", Vector3(-16.6, 0, -10.3), -0.52, -0.2],
		["secret_fidget_chin_hand_r", Vector3(-16.6, 0, -10.3), -0.52, -0.2],
		["secret_fidget_elbows_hand_l", Vector3(-16.6, 0, -10.3), -0.52, -0.2],
		["secret_fidget_elbows_hand_r", Vector3(-16.6, 0, -10.3), -0.52, -0.2],
		["secret_fidget_chin_side_hand_r", Vector3(-17.125, 0, -12.42), -1.77, -0.25],
		["secret_fidget_chin", Vector3(-16.6, 0, -10.3), -0.52, -0.2],
		["secret_fidget_side", Vector3(-16.6, 0, -10.3), -0.52, -0.2],
		["secret_fidget_side_left", Vector3(-16.6, 0, -10.3), -0.52, -0.2],
		["secret_exit", Vector3(-15.6, 0, -8.4), PI + 0.25, -0.15],
		["secret_library", Vector3(-17.2, 0, -12.6), PI / 2.0, 0.05],
		["secret_ladder", Vector3(-18.1, 0, -7.9), 0.75, 0.1],
		["secret_cellar", Vector3(-17.8, 0, -12.0), -PI / 2.0, 0.05],
		["secret_cellar_rack", Vector3(-16.3, 0, -15.6), -PI / 2.0, -0.2],   # one rack close up
		["secret_case", Vector3(-15.8, 0, -10.24), -PI / 2.0, -0.1],
		["secret_rack", Vector3(-15.6, 0, -12.6), -PI / 2.0 + 0.35, -0.25],
		["lights", Vector3(0, 0, 9.0), PI, 0.45],
		["fireplace", Vector3(-17.5, 0, 0.8), PI / 2 + 0.2, -0.3],
		["woodpile", Vector3(-7.7, 0, 11.6), PI / 2, -0.6],
		["fire_pit_close", Vector3(-5.0, 0, 13.6), PI, -0.75],
		["fire_pit_side", Vector3(-5.0, 0, 13.3), PI, -0.3, 1.0],
		["fire_pit_sparks", Vector3(-5.0, 0, 11.5), PI, 0.45, 1.0],
		["fireplace_close", Vector3(-19.4, 0, 0.0), PI / 2, -0.45],
		["woodpile_lounge", Vector3(-18.7, 0, -1.2), PI / 2, -0.6],
		["lawn", Vector3(-1.0, 0, 22.0), PI, -0.15],
		["hot_tub", Vector3(3.6, 0, 23.6), -2.07, -0.2],
		["hot_tub_in", Vector3(7.4, 0, 26.0), -PI / 2, -0.15],
		["swim_bar", Vector3(8.7, 0, 26.3), -PI / 2, -0.1],
		["swim_bar_night", Vector3(8.7, 0, 26.3), -PI / 2, -0.1],
		["swim_bar_order", Vector3(8.65, 0, 26.75), -PI / 2 + 0.25, -0.3, 1.2],
		["tiki_sign", Vector3(7.4, 0, 26.0), -PI / 2, 0.08],
		["tub_bench", Vector3(7.9, 0, 27.45), 0.0, -0.25],
		["tub_stairs", Vector3(4.4, 0, 26.0), -PI / 2, -0.45],
		["tub_guest", Vector3(7.85, 0, 25.5), 0.0, -0.05],
		["tub_guest_face", Vector3(7.85, 0, 25.0), 0.0, 0.0],
		["tub_guest_wide", Vector3(5.4, 0, 27.0), -0.87, -0.35],
		["tub_guest2", Vector3(8.09, 0, 26.43), -2.738, -0.1],
		["tub_guest2_face", Vector3(8.26, 0, 26.84), -2.738, 0.0],
		["tub_guest2_hug", Vector3(8.26, 0, 26.84), -2.738, -0.25],
		["tub_guest2_hug_side", Vector3(8.25, 0, 26.75), -2.38, -0.4, 1.2],
		["tub_guest2_eyes", Vector3(8.26, 0, 26.84), -2.738, 0.0],
		["tub_sitter_eyes", Vector3(8.26, 0, 26.84), -2.738, 0.0],
		["tub_guest2_wide", Vector3(4.6, 0, 28.3), -1.23, -0.3],
		["tub_guest2_side", Vector3(6.93, 0, 27.03), -PI / 2, -0.15],
		["tub_sitter", Vector3(7.62, 0, 26.31), 2.42, -0.35],
		["tub_sitter_face", Vector3(7.36, 0, 26.61), 2.42, -0.1],
		["tub_sitter_wide", Vector3(4.9, 0, 26.3), -1.92, -0.3],
		["tub_sitter_back", Vector3(5.64, 0, 28.56), -0.724, -0.35],
		["tub_sitter_side", Vector3(5.48, 0, 27.42), -1.52, -0.65],
		["tub_bather_arm", Vector3(8.75, 0, 24.75), 1.13, -0.2, 1.1],
		["tub_bather_hand", Vector3(7.75, 0, 25.35), 0.0, -0.75, 1.2],
		["tub_bather_hand_close", Vector3(7.7, 0, 25.0), 0.0, -1.0, 1.0],
		["tub_guest2_bar", Vector3(8.25, 0, 26.75), -2.38, -0.4, 1.2],
		["tub_beer", Vector3(6.85, 0, 23.75), PI, -0.6],
		["tub_fidget_arm", Vector3(8.09, 0, 26.43), -2.738, -0.25, 1.2],
		["tub_fidget_thigh", Vector3(7.85, 0, 25.5), 0.0, -0.35, 1.2],
		["tub_fidget_kick", Vector3(7.85, 0, 25.5), 0.0, -0.35, 1.2],
		["tub_fidget_kick2", Vector3(8.09, 0, 26.43), -2.738, -0.35, 1.2],
		["tub_fidget_hair", Vector3(7.85, 0, 25.5), 0.0, -0.15, 1.2],
		["tub_sitter_hair", Vector3(7.62, 0, 26.31), 2.42, -0.15, 1.2],
		["tub_sitter_stretch", Vector3(7.62, 0, 26.31), 2.42, 0.0, 1.2],
		["tub_sitter_splash", Vector3(7.62, 0, 26.31), 2.42, -0.4, 1.2],
		["tub_sitter_lean", Vector3(5.48, 0, 27.42), -1.52, -0.65],
		["lawn_house", Vector3(3.6, 0, 27.0), 0.0, 0.0],
		["patio_door", Vector3(0.3, 0, 12.0), 0.0, 0.0],
		["facade", Vector3(0, 0, 36.0), 0.0, 0.2],
		["facade_corner", Vector3(-11.5, 0, 22.5), 0.35, 0.3],
		["facade_door", Vector3(0, 0, 10.5), 0.0, 0.4],
		["facade_column", Vector3(-4.6, 0, 9.6), -0.5, 0.75],
		["facade_roof", Vector3(-13.0, 0, 17.0), 0.25, -0.3, 13.5],
		["cake", Vector3(0, 0, 0.6), 0.0, -0.75],
		["scoreboard", Vector3(13.0, 0, -1.2), 0.15, 0.2],
		["gravity", Vector3(12.0, 0, 4.9), PI, -0.15],
		["art_snakes", Vector3(-3.8, 0, -4.4), 0.0, 0.1],
		["art_west", Vector3(-4.0, 0, 0.0), PI / 2, 0.05],
		["art_east", Vector3(4.0, 0, 0.0), -PI / 2, 0.05],
		["card_table", Vector3(-11.5, 0, -1.9), 0.0, -0.45],
		["hearth", Vector3(-18.3, 0, 0.0), PI / 2, -0.25],
		["lounge_table", Vector3(-16.4, 0, 1.2), PI / 2 + 0.7, -0.5],
		["sofa_close", Vector3(0, 0, -0.4), PI, -0.35],
		["art_lounge", Vector3(-9.6, 0, 0.0), -PI / 2, 0.08],
		["jukebox", Vector3(-11.0, 0, 5.1), PI, -0.25],
		["jukebox_far", Vector3(-11.5, 0, 3.3), PI - 0.15, -0.1],
		["jukebox_board", Vector3(-12.2, 0, 5.6), PI, -0.12],
		["arcade_wide", Vector3(0, 0, -8.0), 0.0, -0.08],
		["arcade_back", Vector3(0, 0, -25.5), PI, -0.08],
		["cabinets", Vector3(-1.0, 0, -23.4), 0.0, -0.15],
		["pinball", Vector3(-1.6, 0, -25.05), 0.0, -0.75],
		["maze", Vector3(-4.6, 0, -25.25), 0.0, -0.2],
		["racer", Vector3(2.4, 0, -24.1), 0.0, -0.2],
		["gallery", Vector3(9.4, 0, -16.6), 0.0, -0.1],
		["skee", Vector3(7.7, 0, -14.45), -PI / 2, -0.35],
		["hoops", Vector3(7.4, 0, -10.2), -PI / 2, 0.05],
		["bar", Vector3(-9.0, 0, -17.0), PI / 2, -0.12],
		["bartender", Vector3(-11.0, 0, -17.0), PI / 2, -0.05],
		["bartender_serve", Vector3(-11.2, 0, -15.5), PI / 2 + 0.35, -0.2],
		["hands", Vector3(0, 0, 4.0), 0.0, 0.0],
		["menu", Vector3(0, 0, 4.0), 0.0, 0.0],
		["menu_travel", Vector3(0, 0, 4.0), 0.0, -0.4],
		["menu_music", Vector3(0, 0, 4.0), 0.0, -0.4],
		["menu_settings", Vector3(0, 0, 4.0), 0.0, -0.4],
		["menu_debug", Vector3(0, 0, 4.0), 0.0, -0.4],
		["menu_tune", Vector3(0, 0, 4.0), 0.0, -0.4],
		# The performance monitor (lower left), and views with every Debug switch off, each from
		# the spot of a normal view to compare with (patio, hot_tub, fireplace).
		["perf", Vector3(0, 0, 4.0), 0.0, -0.05],
		["dbg_patio_off", Vector3(-2.0, 0, 8.8), PI - 0.2, -0.05],
		["dbg_tub_off", Vector3(3.6, 0, 23.6), -2.07, -0.2],
		["dbg_fireplace_off", Vector3(-17.5, 0, 0.8), PI / 2 + 0.2, -0.3],
		["facade_lawn", Vector3(0, 0, 22.0), 0.0, 0.22],
		["dbg_facade_off", Vector3(0, 0, 22.0), 0.0, 0.22],
		["menu_songs", Vector3(0, 0, 4.0), 0.0, -0.4],
		["menu_songs_typing", Vector3(0, 0, 4.0), 0.0, -0.4],
		["speakers_mantel", Vector3(-19.1, 0, 0.0), PI / 2, -0.05],
		["speaker_mantel_close", Vector3(-19.5, 0, 0.55), PI / 2 - 0.3, -0.3],
		["speakers_ceiling", Vector3(0, 0, -9.0), 0.0, 0.55],
		["games_volume", Vector3(2.1, 0, -8.2), PI, -0.25],
		["speaker_yard", Vector3(-10.4, 0, 35.9), 2.24, -0.35],
		["speaker_yard_far", Vector3(0.0, 0, 29.0), -1.67, -0.1],
		["speaker_patio", Vector3(-1.0, 0, 9.6), 0.5, -0.2],
		["speaker_patio_close", Vector3(-1.95, 0, 8.75), 0.0, -0.35],
		["speaker_yard_gate", Vector3(1.4, 0, 23.0), -0.707, -0.45],
		["speaker_yard_close", Vector3(-11.06, 0, 36.59), 2.108, -0.8],
		["speaker_yard_low", Vector3(-10.55, 0, 36.32), 2.108, -0.55],
		["speakers_secret", Vector3(-17.0, 0, -7.8), 0.15, 0.62],
		["yard_wide", Vector3(1.0, 0, 34.5), 0.0, -0.1],
		["tub_panel", Vector3(4.7, 0, 27.6), -PI / 2, -0.25],
		["tub_panel_side", Vector3(5.3, 0, 28.5), -0.35, -0.3],
		["tub_guests_button", Vector3(11.75, 0, 25.6), PI / 2 - 0.3, -0.65],
		["tiki_boxes", Vector3(12.1, 0, 26.0), PI / 2, -0.5],
		["tiki_torches", Vector3(5.2, 0, 26.0), -PI / 2, 0.05],
		["tiki_steps", Vector3(10.0, 0, 21.6), PI, -0.45],
		["tiki_steps_down", Vector3(10.02, 0, 22.9), PI, -0.85],
		["tiki_pit", Vector3(9.95, 0, 25.0), PI - 0.5, -0.1],
		["tiki_kegs", Vector3(12.0, 0, 27.6), 0.76, -0.5],
		["tiki_pit_keg", Vector3(10.0, 0, 28.0), 0.0, -0.6],
		["tub_guests_off", Vector3(3.6, 0, 23.6), -2.07, -0.2],
		["sky_panel", Vector3(4.875, 0, 8.75), 0.0, -0.5],
		["sky_panel_far", Vector3(2.5, 0, 12.5), -0.2, -0.1],
		# Upstairs (a view's y is the floor it stands on: upstairs.gd).
		["secret_temple", Vector3(-17.5, 0, -12.5), 0.0, 0.05],
		["secret_temple_side", Vector3(-16.5, 0, -15.3), 0.75, 0.05],   # its casing and chair rail, close
		["tower_bottom", Vector3(-17.5, 0, -17.45), 0.0, 0.15],
		["tower_up", Vector3(-17.6, 0, -18.7), 0.4, 1.1],
		["tower_mid", Vector3(-18.39, 1.18, -20.72), -1.45, -0.05],
		["tower_top", Vector3(-18.53, 6.2, -18.83), -0.27, -0.45],
		["upper_hall", Vector3(-17.5, 6.2, -16.6), PI, -0.02],
		["upper_hall_corner", Vector3(-17.6, 6.2, 5.8), -PI / 2, -0.02],
		["upper_arch", Vector3(0, 6.2, 5.0), PI, -0.05],
		["balcony", Vector3(0, 6.2, 7.75), PI, -0.25],
		["balcony_hookah", Vector3(0.3, 6.2, 9.6), 0.25, -0.65],
		["hookah_hoses", Vector3(0.45, 6.2, 9.85), 0.6, -0.85],
		["hookah_held", Vector3(1.3, 6.2, 9.45), 0.9, -0.35],
		["hookah_puff", Vector3(-1.4, 6.2, 9.45), -0.9, -0.1],
		["balcony_from_patio", Vector3(-2.2, 0, 11.6), -0.2, 0.48],
		["balcony_from_lawn", Vector3(0, 0, 24.0), 0.0, 0.12],
		["upper_sky_panel", Vector3(-0.6, 6.2, 5.79), -PI / 2, -0.12],
		# Jumped up onto things (a view's y: stand on what's at about that height there).
		["jump_bar", Vector3(-12.2, 1.11, -20.0), PI, -0.3],
		["jump_table", Vector3(2.6, 1.1, -17.2), PI / 2 + 0.4, -0.45],
		["jump_tiki", Vector3(9.25, 0.48, 26.2), PI / 2, -0.35],
		["jump_rail", Vector3(0, 7.04, 9.96), PI, -0.75],
	]


func _take_shots(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	for i in 12:
		await get_tree().process_frame
	var views := shot_views()
	# Every sky from the top of the patio steps, looking up over the yard, and (skysun_) looking
	# straight at its light, which should be its painted sun or moon.
	for i in Skies.SKIES.size():
		views.append(["sky_%d" % i, Vector3(0, 0, 18.5), PI, 0.3])
		views.append(["skysun_%d" % i, Vector3(0, 0, 18.5), PI, 0.0])
	var hand_demo: Array[Node3D] = []
	for v: Array in views:
		var shot: String = v[0]
		if _shot_only != "" and not shot in _shot_only.split(","):
			continue
		if shot == "bartender_serve":
			place_at(v[1], v[2])
			for i in 150:
				await get_tree().process_frame
		if shot in ["fire_pit_close", "fireplace_close"]:
			# Logs on the fire, burning at all stages, and time for the fire to grow.
			var pit := shot == "fire_pit_close"
			modules["pr"].demo_logs(Vector3(-5.0, 0.32, 15.0) if pit else Vector3(-20.5, 0.08, 0.0), 6 if pit else 4)
			await get_tree().create_timer(4.0).timeout
		if shot == "cabinets":
			# Start the arcade games so their screens show play.
			for k: String in ["pb", "mz", "rc"]:
				modules[k]._on_start()
			controls_captured = null
			for i in 90:
				await get_tree().process_frame
		camera.rotation.x = 0.0
		place_at(v[1], v[2])
		_pitch = v[3]
		camera.rotation.x = _pitch
		if shot.begins_with("sky_") and shot.get_slice("_", 1).is_valid_int():
			modules["sky"].set_sky(int(shot.get_slice("_", 1)), true)
		if shot.ends_with("_night"):
			modules["sky"].set_sky(7, true)   # Starry night
		if shot.begins_with("skysun_"):
			modules["sky"].set_sky(int(shot.get_slice("_", 1)), true)
			var d: Vector3 = sun.global_basis.z
			place_at(v[1], atan2(-d.x, -d.z))
			_pitch = asin(d.y)
			camera.rotation.x = _pitch
		# The hot tub's guests are out for every view but the ones that show them away.
		if modules.has("ht"):
			modules["ht"].set_guests(not shot in ["tub_guests_off", "tub_guests_button"])
		if shot in ["tub_guest2_eyes", "tub_sitter_eyes"]:
			# The guest in teal looking at you from half a metre, a little above her eyes (so hers
			# turn down), zoomed in on her face: her upper lids should meet her irises' tops.
			var g: Node3D = modules["ht"].guest2 if shot == "tub_guest2_eyes" else modules["ht"].guest3
			for other: Node3D in [modules["ht"].guest, modules["ht"].guest2, modules["ht"].guest3]:
				if other and other != g:   # (no fidget in front of the camera)
					other.fidgets = false
					other._fid_kind = ""
			for k in 3:   # (she settles toward the camera, which follows her head)
				var eyes: Vector3 = g._wpos("Head") + g.global_basis.y * 0.07
				var cam: Vector3 = eyes - g.global_basis.z * 0.5 + Vector3.UP * 0.1
				var d := eyes - cam
				place_at(cam, atan2(-d.x, -d.z))
				camera.position.y = cam.y - origin.global_position.y
				_pitch = asin(d.normalized().y)
				camera.rotation.x = _pitch
				g._blink_wait = 99.0
				g._blink_t = -1.0
				g._gaze._seen["me"] = true
				g._gaze._person = "me"
				g._gaze._hold = 99.0
				await get_tree().create_timer(0.7).timeout
			camera.fov = 16.0
		if shot.begins_with("tub_fidget"):
			# Both bench guests mid-fidget (their resting pose is the other tub views).
			var kick := shot.contains("kick")
			modules["ht"].guest.start_fidget("kick" if kick else "hair" if shot.contains("hair") else "thigh", 1.0)
			modules["ht"].guest2.start_fidget("kick" if kick else "lip", -1.0)
			await get_tree().create_timer(0.9).timeout
		if shot.begins_with("tub_guest2_hug"):
			# The guest in teal with her arms crossed in the water (her "hug" fidget).
			modules["ht"].guest2.start_fidget("hug", 1.0)
			await get_tree().create_timer(3.0).timeout
		if shot in ["tub_sitter_hair", "tub_sitter_stretch", "tub_sitter_splash", "tub_sitter_lean"]:
			# The guest on the lip mid-fidget.
			modules["ht"].guest3.start_fidget(shot.get_slice("_", 2), 1.0)
			await get_tree().create_timer(2.0 if shot == "tub_sitter_lean" else 1.0).timeout
		if shot.begins_with("secret_"):
			modules["sr"].demo("cracked" if shot.begins_with("secret_cracked") else "open" if shot in ["secret_open", "secret_room", "secret_room_back", "secret_guest", "secret_guest_panel", "secret_guest_reach", "secret_desk_side", "secret_desk_lean"] or shot.begins_with("secret_fidget_") else "shut")
		if shot.begins_with("secret_fidget_"):
			var fid: Array = {"secret_fidget_lean": ["desk_hands_lean", 2.5], "secret_fidget_lean_side": ["desk_hands_lean", 13.5], "secret_fidget_lean_deep": ["desk_hands_lean", 13.5], "secret_fidget_elbows": ["desk_elbows", 6.0],
				"secret_fidget_elbows_front": ["desk_elbows", 2.8], "secret_fidget_hops": ["stand_hops", 1.0], "secret_fidget_chin": ["desk_elbows", 6.0],
				"secret_fidget_side": ["desk_side_lean_right", 3.0], "secret_fidget_side_left": ["desk_side_lean_left", 10.0],
				"secret_fidget_lean_hands": ["desk_hands_lean", 2.5], "secret_fidget_elbows_hands": ["desk_elbows", 2.8],
				"secret_fidget_chin_hands": ["desk_elbows", 6.0], "secret_fidget_side_hands": ["desk_side_lean_right", 3.0],
				"secret_fidget_lean_hand_l": ["desk_hands_lean", 2.5], "secret_fidget_lean_hand_r": ["desk_hands_lean", 2.5],
				"secret_fidget_chin_hand_r": ["desk_elbows", 6.0], "secret_fidget_elbows_hand_l": ["desk_elbows", 2.8], "secret_fidget_elbows_hand_r": ["desk_elbows", 2.8], "secret_fidget_chin_side_hand_r": ["desk_elbows", 6.0]}[shot]
			modules["sr"].guest.anim.show_fidget(fid[0], fid[1])
			camera.fov = 50.0
			if shot.ends_with("_hands") or shot.contains("_hand_"):
				# Aimed at the middle of her hands (her right alone in the side lean, one in _hand_l
				# and _hand_r), zoomed in.
				var gp = modules["sr"].guest.poser
				var at := Vector3.ZERO
				var k := 0
				for l: Array in gp._limbs:
					var only := -1.0 if shot == "secret_fidget_side_hands" or shot.ends_with("_r") else (1.0 if shot.ends_with("_l") else 0.0)
					if not l[6] and (only == 0.0 or signf(float(l[5])) == only):
						at += gp._sk.global_transform * gp._bone_o(l[2])
						k += 1
				camera.look_at(at / k)
				camera.fov = 8.0 if shot.contains("_hand_") else (16.0 if shot == "secret_fidget_side_hands" else 26.0)
		if shot == "secret_guest_reach":
			modules["sr"].guest.poser.demo_reach()
		if shot == "secret_desk_lean":
			modules["sr"].guest.poser.hands_on_desk()
			camera.fov = 22.0
		if shot == "secret_guest_panel":
			toggle_tune_panel("Guest", "Secret room guest")
			if shot == "secret_book_open":
				modules["sr"].demo_book(camera.global_transform, "694")
			await get_tree().create_timer(0.6).timeout
		if shot == "hookah_held":
			# The mouthpiece held up in front of you (hose stretched), someone drawing on it.
			modules["hk"].demo(true, camera.global_transform * Transform3D(Basis(Vector3.UP, 0.6) * Basis(Vector3.RIGHT, 0.3), Vector3(0.12, -0.18, -0.42)))
		if shot == "hookah_puff":
			# A big puff breathed out by someone a metre in front of you, across the view.
			var at: Vector3 = camera.global_transform * Vector3(0.3, -0.05, -1.3)
			modules["hk"].puff(at, camera.global_transform.basis.x * -1.0, 1.0)
			await get_tree().create_timer(1.2).timeout
		if shot == "pool_splash":
			# A big splash (a jump off the balcony) in front of you.
			modules["pl"].splash(Vector3(3.3, Mansion.WATER_Y, 15.9), 1.0)
			await get_tree().create_timer(0.35).timeout
		if shot == "pool_under":
			# Under in the deep end, just after a dive, floating back up.
			_set_floor(-3.4)
			_airborne = true
			_vy = 0.0
		if shot == "menu":
			menu.open_at(camera.global_transform)
		if shot in ["menu_travel", "menu_settings", "menu_debug", "menu_tune"]:
			if shot == "menu_debug":
				# A few switches off, so the page shows both states.
				debug.set_switch("fires", false)
				debug.set_switch("guests", false)
				set_perf_monitor(true)
			if shot == "menu_tune" and not tune.live().is_empty():
				tune.nudge(tune.live()[0], 3.0)   # one moved, so the page shows both states
			menu.open_at(camera.global_transform)
			menu.show_page({"menu_travel": "Travel", "menu_settings": "Settings", "menu_debug": "Debug", "menu_tune": "Tune"}[shot])
		if shot == "perf":
			set_perf_monitor(true)
			await get_tree().create_timer(3.0).timeout   # a few seconds of graph
		if shot == "dbg_facade_off":   # just the facade (compare with facade_lawn)
			debug.set_switch("facade", false)
		elif shot.begins_with("dbg_"):
			for s: Array in Debug.SWITCHES:
				if not s[0] in ["msaa", "culling"]:
					debug.set_switch(s[0], false)
			await get_tree().create_timer(0.5).timeout
		if shot in ["jukebox_board", "menu_songs", "menu_songs_typing"] and modules["jb"].queue.is_empty():
			# A song on and two queued, with the art in place.
			modules["jb"].pick_song(3)
			modules["jb"].enqueue(modules["jb"].bundled_entry(5))
			modules["jb"].enqueue(modules["jb"].bundled_entry(8))
			await get_tree().create_timer(2.5).timeout
		if shot == "menu_songs":
			menu.open_library(camera.global_transform)
		if shot == "menu_songs_typing":
			menu.open_library(camera.global_transform, true)
			for c in "SKA":
				menu._on_search_key(c)
		if shot == "menu_music":
			modules["jb"].set_zone(1, 3, false)
			modules["jb"].set_zone(2, 8, true)
			menu.open_at(camera.global_transform)
			menu.show_page("Music")
		if shot in ["hot_tub_in", "swim_bar", "swim_bar_night", "tub_bench", "tub_guest", "tub_guest_face", "tub_guest2", "tub_guest2_face", "tub_guest2_side", "tub_guest2_hug", "tub_sitter", "tub_sitter_face"]:
			camera.position.y = 1.2   # sitting on a chair, inside the tub
		if v.size() > 4:
			camera.position.y = v[4]   # an eye height of its own (up in the air)
		if shot == "fire_pit_sparks":
			# A puff of sparks on its way up (once the camera's there: GPU particles out of view
			# don't move).
			for h in get_tree().get_nodes_in_group("heat"):
				if h.get("_rise") != null:
					h._rise_in = 60.0   # its own next puff would cut this one short
					h._rise.restart()
			await get_tree().create_timer(1.6).timeout
		if shot == "hands":
			# Both hand models in front of the camera, palms toward each other as if holding
			# controllers: left one open, right one making a fist.
			for i in 2:
				var hm := HandModel.new(i == 1)
				add_child(hm)
				hm.global_transform = camera.global_transform * Transform3D(Basis.IDENTITY, Vector3(-0.13 + i * 0.26, -0.1, -0.45))
				hm.set_curl(0.0 if i == 0 else 1.0, 0.0 if i == 0 else 1.0)
				hand_demo.append(hm)
		for i in 6:
			await get_tree().process_frame
		var img := get_viewport().get_texture().get_image()
		img.save_png("%s/%s.png" % [dir, shot])
		var art: Vector2i = mansion.art_counts()
		print("shot %s: %d draw calls, %d culled, %d/%d artworks live" % [shot, Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), room_cull.hidden_count if room_cull else 0, art.x, art.y])
		menu.close()
		for p: Node in tune_panels.values():
			p.close()
		if shot in ["menu_debug", "perf"] or shot.begins_with("dbg_"):
			debug.reset()
			set_perf_monitor(false)
		if shot.begins_with("secret_"):
			modules["sr"].demo("shut")
		if shot == "hookah_held":
			modules["hk"].demo(false)
		if shot == "menu_tune":
			for e: Dictionary in tune.live():
				tune.reset(e)
		if shot in ["tub_guest2_eyes", "tub_sitter_eyes", "secret_guest_reach"]:
			camera.fov = 75.0   # (Camera3D's default)
			camera.position.y = 1.6
			(modules["ht"].guest2 if shot == "tub_guest2_eyes" else modules["ht"].guest3)._gaze._hold = 0.0
			for other: Node3D in [modules["ht"].guest, modules["ht"].guest2, modules["ht"].guest3]:
				if other:
					other.fidgets = true
		if shot.begins_with("sky") or shot.ends_with("_night"):
			modules["sky"].set_sky(0, true)
		if v.size() > 4 or shot in ["hot_tub_in", "swim_bar", "swim_bar_night", "tub_bench", "tub_guest", "tub_guest_face", "tub_guest2", "tub_guest2_face", "tub_guest2_side", "tub_guest2_hug", "tub_sitter", "tub_sitter_face"]:
			camera.position.y = 1.6
		for hm in hand_demo:
			hm.queue_free()
		hand_demo.clear()
	print("Screenshots saved to ", dir)
	get_tree().quit()
