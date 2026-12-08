extends Node
## Debug switches (the menu's Debug page): turn costly things off one at a time to see what the
## frame rate gains. Local to this headset (nothing is sent), saved in settings, all on at first.
##
## Hiding never touches `layers` (room_cull.gd owns those) nor `visible` (the game shows and hides
## things itself): a hidden visual gets a huge `visibility_range_begin`, so the renderer culls it
## before drawing (and a GPU particle system culled that way isn't simulated either), and a hidden
## light gets a distance fade that ends at once, so it's culled and lights nothing. Each node
## keeps which switches hide it (meta "dbg_off"), so two switches over one thing (a string
## light's halo is under "String lights" and "Glow halos") undo cleanly. Particles and lights made
## later (a hookah puff, a marshmallow flame) are caught as they enter the tree.

const Kit := preload("res://src/core/kit.gd")

## [key, label] in the order the Debug page shows them.
const SWITCHES := [
	["fires", "Fires"],
	["smoke", "Smoke, steam"],
	["lights", "Lamps, lights"],
	["string_lights", "String lights"],
	["halos", "Glow halos"],
	["guests", "Multiplayer"],
	["bartenders", "Bartenders"],
	["tub_refract", "Tub refraction"],
	["pool", "Pool water"],
	["splashes", "Splashes"],   # off: pool.gd makes no spray (the splash is still heard)
	["art", "Live art"],
	["facade", "Facade, cellar"],   # also the secret room's books and bottles
	["msaa", "MSAA"],   # not on/off: steps through MSAA_LEVELS (cycle_msaa)
	["culling", "Room culling"],
]
## The 3D render scale choices (the viewport's scaling_3d_scale). Not saved: a scale that
## misbehaved on the headset shouldn't come back at the next start.
const RENDER_SCALES := [1.0, 0.85, 0.7]
## The display refresh rates to try (Hz; the Quest 3 also has 80). The game asks for 90 at the
## start (main._on_session_begun); physics runs at the same rate. Not saved, like the scale.
const REFRESH_RATES := [72.0, 90.0, 120.0]
## The anti-aliasing (the viewport's msaa_3d) the button steps through, in this order, and their
## names. Godot drops a level the GPU can't do to the highest it can.
const MSAA_LEVELS := [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X, Viewport.MSAA_8X]
const MSAA_NAMES := ["OFF", "2x", "4x", "8x"]
## A visual hidden by a switch is only drawn from further away than this.
const FAR := 1.0e9

var main: Node
## key -> on (true: shown, the normal state).
var on := {}
var render_scale := 1.0
## The headset's refresh rate (Hz), or 0 without one (the desktop).
var refresh_rate := 0.0
## The anti-aliasing now (a Viewport.MSAA_* value; on["msaa"] is whether it's anything but off)
## and the project's own (2x), which reset() goes back to. Saved as "msaa_choice", only when it
## isn't the project's (main.save_settings).
var msaa: int = Viewport.MSAA_DISABLED
var msaa_default: int = Viewport.MSAA_DISABLED


func _init() -> void:
	for s: Array in SWITCHES:
		on[s[0]] = true


## After the world, the games and the room culling are built: applies the switches saved off.
func setup(saved: Dictionary) -> void:
	msaa_default = main.get_viewport().msaa_3d   # the project's 2x on the headset and desktop
	if main.xr and main.xr_interface:
		refresh_rate = main.xr_interface.display_refresh_rate
	for k: String in on:
		if saved.has(k):
			on[k] = bool(saved[k])
	msaa = msaa_default
	if saved.has("msaa_choice"):
		msaa = clampi(int(saved["msaa_choice"]), 0, MSAA_LEVELS.size() - 1)
	elif not on["msaa"]:   # saved before the levels: just on or off
		msaa = Viewport.MSAA_DISABLED
	on["msaa"] = msaa != Viewport.MSAA_DISABLED
	if msaa != msaa_default:
		_apply("msaa")
	for k: String in on:
		if not on[k] and k != "msaa":
			_apply(k)
	if not main.get_tree().node_added.is_connected(_on_added):
		main.get_tree().node_added.connect(_on_added)


func set_switch(key: String, value: bool) -> void:
	if key == "msaa":   # on: the project's level (4x if it has none)
		if value != on["msaa"]:
			set_msaa(Viewport.MSAA_DISABLED if not value else (msaa_default if msaa_default != Viewport.MSAA_DISABLED else Viewport.MSAA_4X))
		return
	if not on.has(key) or on[key] == value:
		return
	on[key] = value
	_apply(key)
	main.save_settings()


func toggle(key: String) -> void:
	if key == "msaa":
		cycle_msaa()
	else:
		set_switch(key, not on.get(key, true))


func set_msaa(level: int) -> void:
	level = clampi(level, 0, MSAA_LEVELS.size() - 1)
	if level == msaa:
		return
	msaa = level
	on["msaa"] = level != Viewport.MSAA_DISABLED
	_apply("msaa")
	main.save_settings()


## The anti-aliasing button: off, 2x, 4x, 8x, off...
func cycle_msaa() -> void:
	set_msaa((msaa + 1) % MSAA_LEVELS.size())


func msaa_name() -> String:
	return MSAA_NAMES[msaa]


func set_render_scale(s: float) -> void:
	render_scale = s
	main.get_viewport().scaling_3d_scale = s


## The refresh rates the headset offers ([] on the desktop).
func available_rates() -> Array:
	if not main.xr or main.xr_interface == null:
		return []
	return Array(main.xr_interface.get_available_display_refresh_rates())


## Asks the headset for hz (if it offers it) and runs physics at the same rate, so movement and
## grabbing still update once a frame. Returns whether it could.
func set_refresh_rate(hz: float) -> bool:
	var offered := false
	for r: float in available_rates():
		if absf(r - hz) < 0.5:
			hz = r
			offered = true
	if not offered:
		return false
	main.xr_interface.display_refresh_rate = hz
	Engine.physics_ticks_per_second = roundi(hz)
	refresh_rate = hz
	print("Refresh rate: %s (Debug page)" % hz)
	return true


## Everything on again (tests, screenshots).
func reset() -> void:
	for k: String in on:
		if k != "msaa":
			set_switch(k, true)
	set_msaa(msaa_default)
	set_render_scale(1.0)
	set_refresh_rate(90.0)


## How many visuals and lights the switches hide right now: Vector2i(visuals, lights).
func hidden_counts() -> Vector2i:
	var n := Vector2i.ZERO
	for x in _all(main):
		if x.has_meta("dbg_off") and not (x.get_meta("dbg_off") as Dictionary).is_empty():
			if x is Light3D:
				n.y += 1
			else:
				n.x += 1
	return n


func _apply(key: String) -> void:
	var v: bool = on[key]
	match key:
		"msaa":
			var level: int = MSAA_LEVELS[msaa]
			main.get_viewport().msaa_3d = level
		"culling":
			if main.room_cull:
				main.room_cull.enabled = v
		"guests":
			if main.modules.has("ht"):
				main.modules["ht"].set_debug_hidden(not v)
			# The secret room's guest too (her clip stands still while she's hidden).
			if main.modules.has("sr") and main.modules["sr"].guest and main.modules["sr"].guest.visual():
				_mark_tree(main.modules["sr"].guest.visual(), key, not v)
		"tub_refract":
			if main.modules.has("ht"):
				main.modules["ht"].no_refract = not v
		"art":
			main.mansion.art_still = not v
		"splashes":
			pass   # pool.gd reads on["splashes"] when a splash comes: off, it makes no particles at all
		_:
			for n in _targets(key):
				_mark_tree(n, key, not v)


## The nodes a hiding switch covers (each with everything under it).
func _targets(key: String) -> Array:
	match key:
		"fires":
			return _group("dbg_fire")
		"smoke":
			return _group("dbg_smoke")
		"string_lights":
			return main.mansion.string_lights
		"pool":
			return main.mansion.pool_nodes
		"facade":
			return main.mansion.facade_detail + main.mansion.cellar_detail
		"bartenders":
			var out := []
			for k: String in ["bt", "bt2"]:
				if main.modules.has(k) and main.modules[k].visual():
					out.append(main.modules[k].visual())
			return out
		"lights", "halos":
			var out := []
			for n in _all(main):
				if _is_target(n, key):
					out.append(n)
			return out
	return []


## Whether one node (not its children) belongs to a switch that picks things by what they are.
func _is_target(n: Node, key: String) -> bool:
	match key:
		"fires":
			return n.is_in_group("dbg_fire")
		"smoke":
			return n.is_in_group("dbg_smoke")
		"lights":
			return n is Light3D and not n is DirectionalLight3D
		"halos":
			var gi := n as GeometryInstance3D
			return gi != null and gi.material_override != null and gi.material_override.has_meta("halo")
	return false


func _group(g: String) -> Array:
	var out := []
	for n in main.get_tree().get_nodes_in_group(g):
		if main.is_ancestor_of(n):
			out.append(n)
	return out


func _all(root: Node) -> Array[Node]:
	return root.find_children("*", "", true, false)


func _mark_tree(n: Node, key: String, off: bool) -> void:
	if n == null or not is_instance_valid(n):
		return
	_mark(n, key, off)
	for c in n.find_children("*", "", true, false):
		_mark(c, key, off)


## Records that switch `key` hides (or no longer hides) n, and hides or shows it to match.
func _mark(n: Node, key: String, off: bool) -> void:
	if not (n is GeometryInstance3D or n is Light3D):
		return
	var d: Dictionary = n.get_meta("dbg_off", {})
	var was := not d.is_empty()
	if off:
		d[key] = true
	else:
		d.erase(key)
	n.set_meta("dbg_off", d)
	var now := not d.is_empty()
	if now == was:
		return
	if n is GeometryInstance3D:
		var gi := n as GeometryInstance3D
		if now:
			gi.set_meta("dbg_vrb", gi.visibility_range_begin)
			gi.visibility_range_begin = FAR
		else:
			gi.visibility_range_begin = gi.get_meta("dbg_vrb", 0.0)
	else:
		var l := n as Light3D
		if now:
			l.set_meta("dbg_fade", [l.distance_fade_enabled, l.distance_fade_begin, l.distance_fade_length])
			l.distance_fade_enabled = true
			l.distance_fade_begin = 0.0
			l.distance_fade_length = 0.001
		else:
			var f: Array = l.get_meta("dbg_fade", [false, 40.0, 10.0])
			l.distance_fade_enabled = f[0]
			l.distance_fade_begin = f[1]
			l.distance_fade_length = f[2]


## Something entering the tree (a puff of smoke, a marshmallow catching): hidden too if a switch
## that covers it is off. Checked once it's in, so its groups and material are set.
func _on_added(n: Node) -> void:
	if n is GeometryInstance3D or n is Light3D:
		for k: String in ["fires", "smoke", "lights", "halos"]:
			if not on[k]:
				_late.call_deferred(n)
				return


func _late(n: Node) -> void:
	if not is_instance_valid(n) or not main.is_ancestor_of(n):
		return
	for k: String in ["fires", "smoke", "lights", "halos"]:
		if not on[k] and _is_target(n, k):
			_mark(n, k, true)
