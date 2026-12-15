extends SceneTree
## Two players in one process (each in its own SubViewport world) join the same room on a local
## relay and check that everything is shared: names, poses, Connect Four, air hockey, basketball,
## the backyard games,
## voice, the jukebox, and leaving.
##
##   (in server/) npx wrangler dev --port 8787
##   tools/Godot_v4.7.2-stable_win64_console.exe --headless --xr-mode off --path . -s tests/_multi.gd

const Main := preload("res://src/core/main.gd")
const Voice := preload("res://src/core/voice.gd")
const Kit := preload("res://src/core/kit.gd")
const Upstairs := preload("res://src/house/upstairs.gd")
const HandModel := preload("res://src/player/hand_model.gd")
const Facade := preload("res://src/house/facade.gd")
const Mansion := preload("res://src/house/mansion.gd")
const DiveTower := preload("res://src/hangout/dive_tower.gd")

var server := "ws://127.0.0.1:8787"
var passed := 0
var failed := 0


class FakeHand extends Node3D:
	var held: Node = null
	var velocity := Vector3.ZERO

	func grab_point() -> Vector3:
		return global_position

	func buzz(_a := 0.0, _b := 0.0) -> void:
		pass

	func glove_transform() -> Transform3D:
		return global_transform


## Numbers for the Tune page test to offer up (V0 to V10, each 0.5).
class TuneProbe extends Node:
	var V0 := 0.5
	var V1 := 0.5
	var V2 := 0.5
	var V3 := 0.5
	var V4 := 0.5
	var V5 := 0.5
	var V6 := 0.5
	var V7 := 0.5
	var V8 := 0.5
	var V9 := 0.5
	var V10 := 0.5


func _initialize() -> void:
	_run.call_deferred()


func _make(n: String, room: String) -> Main:
	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.size = Vector2i(64, 64)
	root.add_child(vp)
	var m := Main.new()
	m.test_mode = true
	m.player_name = n
	m.server = server
	m.room_code = room
	vp.add_child(m)
	return m


func _hand(m: Main) -> FakeHand:
	var h := FakeHand.new()
	m.add_child(h)
	return h


func _wait(sec: float) -> void:
	await create_timer(sec).timeout


## The longest hot tub guest g can take to ease into fidget kind (its random stretch at most),
## and a little more.
func _fid_in(g: Node3D, kind: String) -> float:
	return g.fidget_time(kind).x * (1.0 + g.FIDGET_VARY) + 0.15


## Walks m's head to `to` (x, z) in small steps, the way a player's head moves: the body
## follows it, stopped by walls, and the floor follows the body. Gives up when a step gets it
## no nearer (a wall). Returns the floor heights it stood on, in order.
func _walk(m: Main, to: Vector2) -> PackedFloat32Array:
	var floors := PackedFloat32Array()
	var last := INF
	for i in 600:
		var cam := m.camera.global_position
		var d := to - Vector2(cam.x, cam.z)
		if d.length() < 0.01 or d.length() > last - 0.002:
			break
		last = d.length()
		d = d.limit_length(0.07)
		m.origin.global_position += Vector3(d.x, 0, d.y)
		await physics_frame
		await physics_frame
		floors.append(m.floor_level)
	return floors


## Jumps m (as A or X does, unless press is false) while moving its head by `step` (x, z) each
## physics tick for `ticks` ticks, then waits for it to land. Returns its feet's height each tick.
func _hop(m: Main, step := Vector2.ZERO, ticks := 0, press := true) -> PackedFloat32Array:
	if press:
		m.jump()
	var feet := PackedFloat32Array()
	for i in 900:
		if i < ticks:
			m.origin.global_position += Vector3(step.x, 0, step.y)
		await physics_frame
		feet.append(m.floor_level)
		if i >= ticks and not m.airborne():
			break
	return feet


## Jumping (A or X; Space on the laptop): as high at every refresh rate, seen by friends, up
## onto the Game Room's bar and high tables and the hot tub's swim-up counter (standing and
## walking on them, stepping off), over the balcony's railing down to the patio, and never up
## through a ceiling.
func _test_jump(a: Main, b: Main) -> void:
	b.place_at(Vector3(0, 0, 4.0), 0.0)
	a.place_at(Vector3(2.0, 0, 3.0), 0.0)
	await _wait(0.3)
	var tps := Engine.physics_ticks_per_second
	var apex := []
	var air := []
	for hz: int in [72, 90, 120]:
		Engine.physics_ticks_per_second = hz
		await physics_frame
		var feet := await _hop(a)
		apex.append(Array(feet).max())
		air.append(feet.size() / float(hz))
	Engine.physics_ticks_per_second = tps
	var want_air: float = 2.0 * sqrt(2.0 * a.GRAVITY * a.JUMP_HEIGHT) / a.GRAVITY
	var even := true
	for i in 3:
		even = even and absf(apex[i] - a.JUMP_HEIGHT) < 0.01 and absf(air[i] - want_air) < 0.04
	check(even and a.floor_level == 0.0 and not a.airborne(),
		"jump: %.2f m up and back down in %.2f s, the same at 72, 90 and 120 Hz (%.3f/%.3f/%.3f m, %.2f/%.2f/%.2f s)" % [a.JUMP_HEIGHT, want_air,
			apex[0], apex[1], apex[2], air[0], air[1], air[2]])
	# The A button jumps; Bob sees Alice go up; a second press in the air does nothing.
	a.hands[1]._on_button_pressed("ax_button")
	var seen := 0.0
	var top_feet := 0.0
	for i in 200:
		await physics_frame
		if i == 25:
			a.jump()
		seen = maxf(seen, b.avatars[a.my_slot].head_position().y)
		top_feet = maxf(top_feet, a.floor_level)
		if i > 30 and not a.airborne():
			break
	check(top_feet > a.JUMP_HEIGHT - 0.01 and top_feet < a.JUMP_HEIGHT + 0.01 and seen > 1.6 + a.JUMP_HEIGHT - 0.25 and a.floor_level == 0.0,
		"jump: A jumps (feet %.2f m up, no double jump), Bob sees Alice's head %.2f m up" % [top_feet, seen])
	a.controls_captured = a.modules["pb"]
	a.jump()
	await physics_frame
	await physics_frame
	check(not a.airborne() and a.floor_level == 0.0, "jump: not while an arcade machine has the controls")
	a.controls_captured = null

	# The Game Room's bar (its top 1.11 m up): a running jump from the stools lands on it.
	var bar_top := 1.11
	a.place_at(Vector3(-11.0, 0, -16.6), PI / 2.0)   # facing west, at the bar
	await _wait(0.3)
	await _hop(a, Vector2(-0.025, 0), 40)
	var ac := a.camera.global_position
	check(absf(a.floor_level - bar_top) < 0.005 and not a.airborne() and ac.x < -11.8 and ac.x > -12.6,
		"jump: Alice jumps up onto the Game Room's bar (feet %.3f m up at x %.2f)" % [a.floor_level, ac.x])
	await _wait(0.6)
	var bh: float = b.avatars[a.my_slot].head_position().y
	await _walk(a, Vector2(-12.2, -19.0))
	check(absf(a.floor_level - bar_top) < 0.005 and absf(bh - bar_top - 1.6) < 0.05,
		"jump: she walks along the bar top, and Bob sees her standing up there (head %.2f m)" % bh)
	var fall_from := a.floor_level
	await _walk(a, Vector2(-10.8, -19.0))
	await _wait(0.8)
	check(a.floor_level == 0.0 and not a.airborne() and fall_from > 1.0, "jump: off the bar's front, she drops to the floor")
	# A high table (top 1.1 m): straight up (the body walks through furniture, so from inside
	# it) and down off it.
	a.place_at(Vector3(2.6, 0, -17.2), 0.0)
	await _wait(0.3)
	await _hop(a)
	check(absf(a.floor_level - 1.1) < 0.005, "jump: onto a high table in the Game Room (%.3f m)" % a.floor_level)
	await _walk(a, Vector2(2.6, -16.0))
	await _wait(0.8)
	check(a.floor_level == 0.0, "jump: off the table, back on the floor")
	# More tops: the air hockey table, the lounge's card table, the patio's umbrella table, a
	# lounger (and up its backrest) and a cornhole board (it slopes).
	for t: Array in [["the air hockey table", Vector3(-6.5, 0, -13.0), 0.8], ["the lounge's card table", Vector3(-11.5, 0, -4.0), 0.75],
			["the patio's umbrella table", Vector3(-7.1, 0, 9.7), 0.76], ["a lounger by the pool", Vector3(1.05, 0, 14.65), 0.42]]:
		a.place_at(t[1], 0.0)
		await _wait(0.2)
		await _hop(a)
		check(absf(a.floor_level - t[2]) < 0.005 and not a.airborne(), "jump: onto %s (%.3f m)" % [t[0], a.floor_level])
	await _walk(a, Vector2(0.15, 14.65))   # west, up the lounger's backrest
	var back := a.floor_level
	await _walk(a, Vector2(-0.6, 14.65))
	await _wait(0.8)
	check(back > 0.6 and back < 0.85 and a.floor_level == 0.0, "jump: up the lounger's backrest (%.2f m) and off its end" % back)
	var board: Node3D = a.modules["pr"]._boards[0]
	var at_board := board.global_position
	a.place_at(Vector3(at_board.x, 0, at_board.z), 0.0)
	await _wait(0.2)
	await _hop(a)
	var board_top := board.to_global(Vector3(0, 0.0125, 0)).y
	var low := a.floor_level
	await _walk(a, Vector2(at_board.x, at_board.z - 0.4))   # toward its raised end
	check(absf(low - board_top) < 0.01 and a.floor_level > low + 0.05 and not a.airborne(),
		"jump: onto a cornhole board (%.3f m) and up its slope (%.3f m)" % [low, a.floor_level])

	# The hot tub's swim-up counter: from the water, a jump at it lands her on top. She can't
	# walk off it into the bartender's pit, and stepping off the front puts her back in the tub.
	var aht: Node = a.modules["ht"]
	var to_bar: Vector3 = aht.global_transform.basis * Vector3(0, 0, -1)
	var at_bar: Vector3 = aht.global_transform * Vector3(0.2, 0, aht.Z_BACK + 0.35)
	var in_tub: float = aht.FLOOR_Y - aht.GROUND
	a.place_at(Vector3(at_bar.x, 0, at_bar.z), aht.rotation.y)
	await _wait(0.3)
	await _walk(a, Vector2(at_bar.x + to_bar.x * 0.4, at_bar.z + to_bar.z * 0.4))
	var l: Vector3 = aht.to_local(a.camera.global_position)
	check(absf(a.floor_level - in_tub) < 0.005 and l.z > aht.Z_BACK + 0.15, "jump: wading, the counter stops Alice (%.2f from it)" % (l.z - aht.Z_BACK))
	await _hop(a, Vector2(to_bar.x, to_bar.z) * 0.02, 30)
	var counter_y: float = aht.global_position.y + aht.COUNTER_TOP
	l = aht.to_local(a.camera.global_position)
	check(absf(a.floor_level - counter_y) < 0.005 and l.z < aht.COUNTER_Z.y and l.z > aht.COUNTER_Z.x + 0.1,
		"jump: out of the water up onto the tiki bar's counter (feet %.2f m, %.2f m over the tub's floor)" % [a.floor_level, a.floor_level - in_tub])
	var pit: Vector3 = aht.global_transform * Vector3(0.2, 0, aht.Z_BACK - 0.8)
	await _walk(a, Vector2(pit.x, pit.z))
	l = aht.to_local(a.camera.global_position)
	check(absf(a.floor_level - counter_y) < 0.005 and l.z > aht.COUNTER_Z.x + 0.15, "jump: she can't walk off the counter into the bartender's pit")
	await _walk(a, Vector2(at_bar.x, at_bar.z))
	await _wait(0.8)
	check(absf(a.floor_level - in_tub) < 0.005 and absf(a.origin.position.y - in_tub) < 0.01 and not a.airborne(),
		"jump: off the counter's front, back down into the water")

	# Over the balcony's railing: it stops her walking, a jump clears it and she falls to the
	# patio: up once, then down, never faster than MAX_FALL, and still on landing.
	var top: float = Upstairs.TOP
	var rail_z: float = Facade.Z_IN + Facade.BALCONY_D - 0.2
	a.place_at(Vector3(0.0, top, 9.0), PI)
	await _wait(0.3)
	await _walk(a, Vector2(0.0, 10.5))
	check(a.camera.global_position.z < rail_z - 0.15 and a.floor_level == top, "jump: on the balcony, its railing stops Alice")
	var feet := await _hop(a, Vector2(0, 0.025), 50)
	var peak := 0
	for i in feet.size():
		if feet[i] > feet[peak]:
			peak = i
	var smooth := true
	var fastest := 0.0
	for i in range(peak + 1, feet.size()):
		smooth = smooth and feet[i] <= feet[i - 1]
		fastest = maxf(fastest, (feet[i - 1] - feet[i]) * Engine.physics_ticks_per_second)
	var landed := a.floor_level
	await _wait(0.3)
	check(landed == 0.0 and a.floor_level == 0.0 and a.camera.global_position.z > rail_z + 0.2 and smooth and fastest <= a.MAX_FALL + 0.01
		and feet.size() / float(Engine.physics_ticks_per_second) < 1.8,
		"jump: over the balcony's railing and down to the patio (%.2f s in the air, at most %.1f m/s, landed at z %.2f)" % [feet.size() / float(Engine.physics_ticks_per_second), fastest, a.camera.global_position.z])
	# Under the upstairs hallway's ceiling (3 m up) the jump stops short of it.
	a.place_at(Vector3(-17.5, top, -5.0), 0.0)
	await _wait(0.3)
	var eye := 0.0
	a.jump()
	for i in 200:
		await physics_frame
		eye = maxf(eye, a.camera.global_position.y)
		if i > 5 and not a.airborne():
			break
	check(eye <= Upstairs.CEIL - a.HEAD_ROOM + 0.005 and eye > Upstairs.CEIL - 0.5 and a.floor_level == top,
		"jump: in the upper hallway her eyes stop %.2f m under the ceiling" % (Upstairs.CEIL - eye))
	await _test_pool(a, b)
	await _test_dive(a, b)
	a.place_at(Vector3(0, 0, 2.0), 0.0)   # where _test_debug takes its culling baseline
	await _wait(0.3)


## The pool: you can't walk in, but you can jump in (a splash everyone sees, and the water slows
## the fall), walk about in it but not jump out, and climb out (or walk in) by the ladder.
func _test_pool(a: Main, b: Main) -> void:
	var edge := Mansion.POOL.position.x
	var lz := Mansion.LADDER_Z
	a.place_at(Vector3(edge - 0.8, 0, 11.8), -PI / 2.0)   # facing east, at the shallow end's west side
	await _wait(0.3)
	await _walk(a, Vector2(edge + 1.0, 11.8))
	check(a.floor_level == 0.0 and a.camera.global_position.x < edge - 0.3, "pool: Alice can't walk in (stopped at x %.2f)" % a.camera.global_position.x)
	var seen_a: int = a.modules["pl"].splashes
	var seen_b: int = b.modules["pl"].splashes
	var feet := await _hop(a, Vector2(0.03, 0), 45)
	var fastest_in := 0.0
	for i in range(1, feet.size()):
		if feet[i] < Mansion.WATER_Y - 0.4:
			fastest_in = maxf(fastest_in, (feet[i - 1] - feet[i]) * Engine.physics_ticks_per_second)
	await _wait(0.4)
	check(absf(a.floor_level - Mansion.POOL_FLOOR) < 0.005 and not a.airborne() and a.camera.global_position.x > edge + 0.2
		and fastest_in < 5.0,
		"pool: a jump takes her in, down to its floor (%.2f m; the water slows her to %.1f m/s)" % [a.floor_level, fastest_in])
	check(a.modules["pl"].splashes == seen_a + 1 and b.modules["pl"].splashes == seen_b + 1 and b.modules["pl"].last_k > 0.1,
		"pool: a splash, and Bob sees it too (strength %.2f)" % b.modules["pl"].last_k)
	await _wait(0.4)
	var bh: float = b.avatars[a.my_slot].head_position().y
	check(absf(bh - (Mansion.POOL_FLOOR + 1.6)) < 0.05, "pool: Bob sees her standing in the water (head %.2f m)" % bh)
	a.jump()
	for i in 20:
		await physics_frame
	check(not a.airborne() and absf(a.floor_level - Mansion.POOL_FLOOR) < 0.005, "pool: she can't jump out")
	await _walk(a, Vector2(edge - 1.0, 11.8))
	check(a.camera.global_position.x > edge + 0.15 and absf(a.floor_level - Mansion.POOL_FLOOR) < 0.005, "pool: its wall keeps her in (x %.2f)" % a.camera.global_position.x)
	# Out by the ladder: up between its rails, an even climb, onto the coping and clear.
	await _walk(a, Vector2(edge + 1.4, lz))
	var climb := await _walk(a, Vector2(edge - 0.9, lz))
	var even := true
	for i in range(1, climb.size()):
		even = even and climb[i] >= climb[i - 1] - 0.0001
	check(a.floor_level == 0.0 and not a.airborne() and a.camera.global_position.x < edge - 0.6 and even and climb.size() > 10,
		"pool: up the ladder and out (%d steps, x %.2f)" % [climb.size(), a.camera.global_position.x])
	# Out again, the wall round the pool is back.
	await _walk(a, Vector2(edge - 0.9, 11.8))
	await _walk(a, Vector2(edge + 1.0, 11.8))
	check(a.floor_level == 0.0 and a.camera.global_position.x < edge - 0.3, "pool: once out, she can't walk back in but by the ladder")
	# In down the ladder: no splash for walking in.
	await _walk(a, Vector2(edge - 0.9, lz))
	seen_a = a.modules["pl"].splashes
	await _walk(a, Vector2(edge + 1.6, lz))
	check(absf(a.floor_level - Mansion.POOL_FLOOR) < 0.005 and a.modules["pl"].splashes == seen_a, "pool: she walks back in down the ladder")


## Climbs m up `lad` hand over hand with two fake hands on its rig (they move with it, like real
## ones): each takes hold of a rail a little under the eyes and pulls down 0.6 m, the other takes
## hold, the first lets go. `down` reverses it (push up to climb down) until the ground. Returns
## the feet's height each tick. The last hand still holds on.
func _climb(m: Main, hands: Array, lad: Node, down := false) -> PackedFloat32Array:
	var feet := PackedFloat32Array()
	var prev: FakeHand = null
	for stroke in 24:
		if (not down and m.floor_level >= lad.top - 0.25) or (down and m.floor_level <= lad.bottom + 0.001 and stroke > 0):
			break
		var h: FakeHand = hands[stroke % 2]
		var side := -1.0 if stroke % 2 == 0 else 1.0
		var y := minf(m.camera.global_position.y - (0.7 if down else 0.2), lad.top + DiveTower.OVER - 0.05)
		var rail: Vector3 = lad.foot + lad.across * side * DiveTower.LADDER_HALF
		h.global_position = Vector3(rail.x, y, rail.z)
		m.try_grab(h)
		if h.held != lad:
			break
		if prev:
			m.release(prev)
		prev = h
		for i in 30:
			h.position.y += 0.02 if down else -0.02
			await physics_frame
			feet.append(m.floor_level)
	return feet


## The diving tower: up its ladders hand over hand (letting go halfway drops you, and you can
## climb back down) to the 6, 20 and 40 ft decks, a bounce off the 40 ft board into the deep end
## (under, then floating up to tread water), swimming to the shallow end, and the 6 ft board's
## spring: a higher jump, a rebound on landing, the boing heard by a friend.
func _test_dive(a: Main, b: Main) -> void:
	var low: Node = a.mansion.ladders[0]
	var high: Node = a.mansion.ladders[1]
	var h1 := FakeHand.new()
	var h2 := FakeHand.new()
	a.origin.add_child(h1)
	a.origin.add_child(h2)
	var lz := DiveTower.LADDER_Z
	var foot := Vector3(DiveTower.DECK.position.x - 0.45, 0, lz)
	# Let go halfway up: she falls back down.
	a.place_at(foot, -PI / 2.0)   # facing east, at the first ladder
	await _wait(0.3)
	var h := h1
	h.global_position = Vector3((low.segs[0][0] as Vector3).x, a.camera.global_position.y - 0.2, lz - DiveTower.LADDER_HALF)
	a.try_grab(h)
	for i in 30:
		h.position.y -= 0.02
		await physics_frame
	var half := a.floor_level
	a.release(h)
	await _wait(0.8)
	check(h1.held == null and half > 0.5 and a.floor_level == 0.0 and not a.climbing() and not a.airborne(),
		"dive: Alice pulls herself %.2f m up the ladder, lets go and drops back down" % half)
	# Up the first ladder to the 6 ft deck.
	var feet := await _climb(a, [h1, h2], low)
	var steady := true
	for i in range(1, feet.size()):
		steady = steady and feet[i] >= feet[i - 1] - 0.0001
	var held_on := a.climbing() and not a.airborne()
	a.release(h1)
	a.release(h2)
	await _wait(0.5)
	var ac := a.camera.global_position
	check(held_on and steady and absf(a.floor_level - DiveTower.LOW) < 0.005 and not a.climbing() and not a.airborne() and ac.x > DiveTower.DECK.position.x + 0.2,
		"dive: hand over hand up to the 6 ft deck (%d ticks), lets go at the top and steps on (x %.2f)" % [feet.size(), ac.x])
	var bh: float = b.avatars[a.my_slot].head_position().y
	check(absf(bh - DiveTower.LOW - 1.6) < 0.06, "dive: Bob sees her up on the deck (head %.2f m)" % bh)
	# Back down: hold the top of the rails, push off the deck, then push up hand over hand.
	h = h1
	h.global_position = Vector3((low.segs[0][0] as Vector3).x, a.camera.global_position.y - 0.7, lz - DiveTower.LADDER_HALF)
	a.try_grab(h)
	for i in 35:
		h.global_position += Vector3(0.02, 0, 0)   # (east: she moves west, out over the ladder)
		await physics_frame
	await _climb(a, [h2, h1], low, true)
	a.release(h1)
	a.release(h2)
	await _wait(0.5)
	check(a.floor_level == 0.0 and not a.airborne() and a.camera.global_position.x < DiveTower.DECK.position.x - 0.15,
		"dive: and climbs back down to the patio (x %.2f)" % a.camera.global_position.x)
	# Up the second ladder, from the deck to the 20 ft platform.
	a.place_at(Vector3(DiveTower.TOP.position.x - 0.45, DiveTower.LOW, lz), -PI / 2.0)
	await _wait(0.3)
	await _climb(a, [h1, h2], high)
	a.release(h1)
	a.release(h2)
	await _wait(0.5)
	ac = a.camera.global_position
	check(absf(a.floor_level - DiveTower.HIGH) < 0.005 and not a.airborne() and ac.x > DiveTower.TOP.position.x + 0.2,
		"dive: up the second ladder to the 20 ft deck (feet %.2f m)" % a.floor_level)
	# On along the walkway to the third ladder and up it to the 40 ft deck.
	var peak: Node = a.mansion.ladders[2]
	a.place_at(Vector3(DiveTower.PEAK_LADDER_X, DiveTower.HIGH, DiveTower.PEAK.end.y + 0.55), 0.0)   # facing north
	await _wait(0.3)
	await _climb(a, [h1, h2], peak)
	a.release(h1)
	a.release(h2)
	await _wait(0.5)
	ac = a.camera.global_position
	check(absf(a.floor_level - DiveTower.PEAK_Y) < 0.005 and not a.airborne() and ac.z < DiveTower.PEAK.end.y - 0.2,
		"dive: from the 20 ft walkway up the third ladder to the 40 ft deck (feet %.2f m, z %.2f)" % [a.floor_level, ac.z])
	# Off the 40 ft board: a jump off its end springs her up higher than a jump, then into the
	# deep end: under, then up to tread water.
	var tip: Vector3 = a.mansion.springboards.tip(2)
	a.place_at(tip + Vector3(0.35, 0, 0), PI / 2.0)   # facing west, near the end
	await _wait(0.3)
	var on_board := absf(a.floor_level - tip.y) < 0.005
	var seen_b: int = b.modules["pl"].splashes
	var b_boings: int = b.mansion.springboards.bounces
	var deepest := INF
	var highest := -INF
	var went_under := false
	var air := 0
	a.jump()
	for i in 1500:
		if i < 30:
			a.origin.global_position += Vector3(-0.025, 0, 0)
		await physics_frame
		air += 1
		deepest = minf(deepest, a.floor_level)
		highest = maxf(highest, a.floor_level)
		went_under = went_under or a.modules["pl"].underwater
		if i > 40 and not a.airborne():
			break
	await _wait(0.3)
	var eyes := a.camera.global_position.y
	var z := a.camera.global_position.z
	check(on_board and highest - tip.y > a.JUMP_HEIGHT + 0.6 and b.mansion.springboards.bounces > b_boings,
		"dive: the 40 ft board springs her %.2f m up (a jump is %.2f), and Bob hears its boing" % [highest - tip.y, a.JUMP_HEIGHT])
	check(went_under and deepest < Mansion.WATER_Y - 2.0 and deepest > Mansion.DEEP_FLOOR and not a.airborne() and absf(eyes - Mansion.WATER_Y - a.FLOAT_EYES) < 0.01
		and z > Mansion.DEEP_Z.x and not a.modules["pl"].underwater,
		"dive: off the 40 ft board into the deep end: %.1f m under, then up to tread water (eyes %.2f m over it, %.1f s)" % [Mansion.WATER_Y - deepest, eyes - Mansion.WATER_Y, air / float(Engine.physics_ticks_per_second)])
	check(b.modules["pl"].splashes == seen_b + 1 and b.modules["pl"].last_k > 0.8, "dive: a big splash for Bob too (%.2f)" % b.modules["pl"].last_k)
	a.jump()
	await _wait(0.2)
	check(not a.airborne(), "dive: no jumping out of the water")
	# Swim to the shallow end and stand.
	await _walk(a, Vector2(5.0, 12.4))
	check(absf(a.floor_level - Mansion.POOL_FLOOR) < 0.005 and not a.airborne(), "dive: she swims to the shallow end and stands (feet %.2f m)" % a.floor_level)
	# The 6 ft board's spring: a jump straight up from it lands back on it and throws her up
	# again, smaller, then she stands (a boing each time).
	a.place_at(Vector3(DiveTower.BOARD_X, DiveTower.BOARD_TOP, 17.6), 0.0)
	await _wait(0.3)
	check(absf(a.floor_level - DiveTower.BOARD_TOP) < 0.005, "dive: on the 6 ft springboard (%.3f m)" % a.floor_level)
	var boings: int = a.mansion.springboards.bounces
	var hops := 0
	var was_up := false
	var top := -INF
	a.jump()
	for i in 600:
		await physics_frame
		top = maxf(top, a.floor_level)
		var up := a.floor_level > DiveTower.BOARD_TOP + 0.01
		if was_up and not up:
			hops += 1
		was_up = up
		if i > 20 and not a.airborne():
			break
	check(hops == 2 and a.mansion.springboards.bounces - boings == 3 and absf(a.floor_level - DiveTower.BOARD_TOP) < 0.005 and not a.airborne()
		and top - DiveTower.BOARD_TOP > a.JUMP_HEIGHT + 0.6,
		"dive: the board springs her %.2f m up, she lands and bounces once more, then stands (%d landings, %d boings)" % [top - DiveTower.BOARD_TOP, hops, a.mansion.springboards.bounces - boings])
	var seen_a: int = a.modules["pl"].splashes
	await _hop(a, Vector2(0, -0.03), 40)
	await _wait(0.3)
	check(a.modules["pl"].splashes == seen_a + 1 and absf(a.camera.global_position.y - Mansion.WATER_Y - a.FLOAT_EYES) < 0.01,
		"dive: off the board, splash, and up to tread water")
	h1.queue_free()
	h2.queue_free()


## Hand tracking with the controllers down, fed from fake trackers: friends see the fingers,
## a pinch is the trigger, a fist the grip, a pinch-drag walks and turns, the left palm to the
## face and a pinch opens the menu, and losing the hand goes back to the controller pose.
func _test_bare_hands(a: Main, b: Main) -> void:
	var cam := a.camera.transform   # in the origin's space, where trackers give joints
	var fwd := -cam.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var right := Vector3(-fwd.z, 0, fwd.x)
	var trackers: Array[XRHandTracker] = []
	var shapes: Array = []   # per hand, its open joints
	var palms: Array = []    # per hand, which way its palm faces
	for i in 2:
		# A hand model posed open in front of Alice, palm down: its bones are the joints.
		var tmpl: Node3D = HandModel.new(i == 1)
		a.origin.add_child(tmpl)
		tmpl.set_curl(0.0, 0.0)
		var at := cam.origin + fwd * 0.35 + Vector3(0, -0.3, 0) + right * (0.15 if i == 1 else -0.15)
		_place_wrist(tmpl, a.origin.global_transform * Transform3D(Basis.looking_at(fwd, Vector3.UP), at))
		shapes.append(_joints_of(tmpl, a.origin))
		palms.append(tmpl.palm_normal())
		tmpl.free()
		var t := XRHandTracker.new()
		t.hand = XRPositionalTracker.TRACKER_HAND_RIGHT if i == 1 else XRPositionalTracker.TRACKER_HAND_LEFT
		t.hand_tracking_source = XRHandTracker.HAND_TRACKING_SOURCE_UNOBSTRUCTED
		_feed(t, shapes[i])
		t.has_tracking_data = true
		a.hands[i].fake_tracker = t
		trackers.append(t)
	await _wait(0.5)
	var ah: Node = a.hands[1]
	check(ah.hand_tracked and a.hands[0].hand_tracked and ah.model.tracked, "bare hands: both of Alice's hands are tracked")
	var tip: Vector3 = ah.model.skeleton.global_transform * ah.model.skeleton.get_bone_global_pose(9).origin
	var want: Vector3 = a.origin.global_transform * (shapes[1][10] as Transform3D).origin
	check(tip.distance_to(want) < 0.01, "bare hands: Alice's model follows her tracked index tip (%.3f m off)" % tip.distance_to(want))
	var pn: Vector3 = ah.model.palm_normal()
	check(pn.dot(palms[1]) > 0.98, "bare hands: her palm faces the way her real one does (%.2f)" % pn.dot(palms[1]))
	var friend: Node = b.avatars[a.my_slot].hands[1]
	var worst := 0.0
	for bone: int in friend.MOVING:
		var qa: Quaternion = ah.model.skeleton.get_bone_pose_rotation(bone)
		var qb: Quaternion = friend.skeleton.get_bone_pose_rotation(bone)
		worst = maxf(worst, qa.angle_to(qb))
	var fr: Vector3 = friend.root.global_position
	var mine: Vector3 = ah.model.root.global_position
	check(worst < 0.05 and fr.distance_to(mine) < 0.03, "bare hands: Bob sees Alice's fingers (worst bone %.3f rad) and hand (%.3f m off)" % [worst, fr.distance_to(mine)])

	# A pinch is the trigger; a fist is the grip and no pinch.
	var pinch: Array = shapes[1].duplicate()
	pinch[5] = Transform3D((pinch[5] as Transform3D).basis, (pinch[10] as Transform3D).origin + Vector3(0, 0.005, 0))
	_feed(trackers[1], pinch)
	await _wait(0.1)
	check(ah.trigger_value() > 0.9 and ah.grip_value() < 0.3, "bare hands: a pinch is the trigger (%.2f, grip %.2f)" % [ah.trigger_value(), ah.grip_value()])
	_feed(trackers[1], shapes[1])
	await _wait(0.1)
	var fist: Array = shapes[1].duplicate()
	for j: int in [15, 20, 25]:
		fist[j] = Transform3D((fist[j] as Transform3D).basis, (fist[0] as Transform3D).origin + Vector3(0, -0.02, 0))
	fist[5] = Transform3D((fist[5] as Transform3D).basis, (fist[10] as Transform3D).origin)
	_feed(trackers[1], fist)
	await _wait(0.1)
	check(ah.grip_value() > 0.9 and ah.trigger_value() == 0.0, "bare hands: a closed hand is the grip, not a pinch (%.2f, %.2f)" % [ah.grip_value(), ah.trigger_value()])
	var p: Transform3D = a.origin.global_transform * (shapes[1][0] as Transform3D)
	check(ah.grab_point().distance_to(p.origin) < 0.05, "bare hands: grabbing happens at the palm")
	_feed(trackers[1], shapes[1])
	await _wait(0.1)

	# Pinch and drag forward with the left hand: Alice walks.
	var lh: Node = a.hands[0]
	var lp: Array = shapes[0].duplicate()
	lp[5] = Transform3D((lp[5] as Transform3D).basis, (lp[10] as Transform3D).origin)
	_feed(trackers[0], lp)
	await _wait(0.1)
	check(lh._drag and lh._anchor.visible, "bare hands: a pinch at nothing starts a drag (hovering %s)" % lh._hover)
	var start := a.camera.global_position
	var moved: Array = []
	for tf: Transform3D in lp:
		moved.append(tf.translated(fwd * 0.1))
	_feed(trackers[0], moved)
	await _wait(0.6)
	var walked := a.camera.global_position - start
	var ahead: Vector3 = a.origin.global_transform.basis * fwd
	check(lh.stick_value().y > 0.99 and walked.dot(ahead) > 0.5, "bare hands: pinch-dragging forward walks (stick %s, %.2f m)" % [lh.stick_value(), walked.dot(ahead)])
	_feed(trackers[0], shapes[0])
	await _wait(0.1)
	check(not lh._drag and lh.stick_value() == Vector2.ZERO, "bare hands: letting go of the pinch stops")

	# Pinch and drag right with the right hand: Alice turns right.
	var f0 := -a.camera.global_transform.basis.z
	var rp: Array = shapes[1].duplicate()
	rp[5] = Transform3D((rp[5] as Transform3D).basis, (rp[10] as Transform3D).origin)
	_feed(trackers[1], rp)
	await _wait(0.1)
	moved = []
	for tf: Transform3D in rp:
		moved.append(tf.translated(right * 0.1))
	_feed(trackers[1], moved)
	await _wait(0.3)
	_feed(trackers[1], shapes[1])
	var f1 := -a.camera.global_transform.basis.z
	check(f0.cross(f1).y < -0.2, "bare hands: pinch-dragging right turns right (%.2f)" % f0.cross(f1).y)
	await _wait(0.1)

	# The left palm to the face and a pinch: the menu.
	cam = a.camera.transform
	fwd = -cam.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var tmpl2: Node3D = HandModel.new(false)
	a.origin.add_child(tmpl2)
	tmpl2.set_curl(0.0, 0.0)
	_place_wrist(tmpl2, a.origin.global_transform * Transform3D(Basis.looking_at(Vector3.UP, fwd), cam.origin + fwd * 0.3 + Vector3(0, -0.2, 0)))
	var palm_up := _joints_of(tmpl2, a.origin)
	tmpl2.free()
	_feed(trackers[0], palm_up)
	await _wait(0.1)
	var was: bool = a.menu.visible
	palm_up[5] = Transform3D((palm_up[5] as Transform3D).basis, (palm_up[10] as Transform3D).origin)
	_feed(trackers[0], palm_up)
	await _wait(0.1)
	check(not was and a.menu.visible and not lh._drag, "bare hands: left palm to the face and a pinch opens the menu")
	a.menu.close()

	# Hands lost (controllers picked up): back to the controller pose.
	for t: XRHandTracker in trackers:
		t.has_tracking_data = false
	await _wait(0.1)
	check(not ah.hand_tracked and not ah.model.tracked and not ah.model.root.top_level, "bare hands: losing the hands goes back to the controller pose")
	for i in 2:
		a.hands[i].fake_tracker = null


## The laser from the index finger (held through a pinch), carrying the menu by its bar on the
## laser, and Settings > Range grab (half a fist aims, a fist flies the thing in; b sees it held).
func _test_reach(a: Main, b: Main) -> void:
	# A controller: the laser starts at the hand mesh's index fingertip, and stays put while the
	# trigger curls that finger round it (it moved with the finger, off what it pointed at).
	var hc: Node = a.hands[1]
	var tip_of := func() -> Vector3:
		return hc.model.skeleton.global_transform * hc.model.skeleton.get_bone_global_pose(hc.BONE_INDEX_TIP).origin
	hc.model.set_curl(0.0, 0.0)
	hc._update_ray(0.0)
	var from_up: Vector3 = hc.ray_from
	var tip_up: Vector3 = tip_of.call()
	hc.model.set_curl(0.0, 1.0)
	var tip_down: Vector3 = tip_of.call()
	hc._update_ray(0.0)
	var from_down: Vector3 = hc.ray_from
	hc.model.set_curl(0.0, 0.0)
	check(not hc.hand_tracked and from_up.distance_to(tip_up) < 0.001 and tip_down.distance_to(tip_up) > 0.01 and from_down.distance_to(from_up) < 0.001,
		"laser: a controller's starts at the index fingertip and stays put as the trigger curls it (the tip moves %.3f m, the laser %.4f m)" % [tip_down.distance_to(tip_up), from_down.distance_to(from_up)])
	var cam := a.camera.transform
	var fwd := -cam.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var right := Vector3(-fwd.z, 0, fwd.x)
	var tmpl: Node3D = HandModel.new(true)
	a.origin.add_child(tmpl)
	tmpl.set_curl(0.0, 0.0)
	_place_wrist(tmpl, a.origin.global_transform * Transform3D(Basis.looking_at(fwd, Vector3.UP), cam.origin + fwd * 0.35 + Vector3(0, -0.3, 0) + right * 0.15))
	var open := _joints_of(tmpl, a.origin)
	tmpl.free()
	var t := XRHandTracker.new()
	t.hand = XRPositionalTracker.TRACKER_HAND_RIGHT
	t.hand_tracking_source = XRHandTracker.HAND_TRACKING_SOURCE_UNOBSTRUCTED
	_feed(t, open)
	t.has_tracking_data = true
	var h: Node = a.hands[1]
	h.fake_tracker = t
	await _wait(0.5)

	# The laser starts at the index knuckle and points along the finger.
	var ox: Transform3D = a.origin.global_transform
	var kn: Vector3 = ox * (open[7] as Transform3D).origin
	var along: Vector3 = (ox.basis * ((open[8] as Transform3D).origin - (open[7] as Transform3D).origin)).normalized()
	check(h.ray_from.distance_to(kn) < 0.005 and h.ray_dir.dot(along) > 0.995,
		"laser: from the index knuckle (%.4f m off) along the finger (%.4f)" % [h.ray_from.distance_to(kn), h.ray_dir.dot(along)])
	# A pinch bending the index finger 35 degrees: the laser holds its way.
	var before: Vector3 = h.ray_dir
	var pinch := open.duplicate()
	var k0: Vector3 = (open[7] as Transform3D).origin
	var axis: Vector3 = (ox.basis.inverse() * right).normalized()
	for j: int in [8, 9, 10]:
		var p: Vector3 = (open[j] as Transform3D).origin
		pinch[j] = Transform3D((open[j] as Transform3D).basis, k0 + (p - k0).rotated(axis, -0.6))
	pinch[5] = Transform3D((pinch[5] as Transform3D).basis, (pinch[10] as Transform3D).origin)
	_feed(t, pinch)
	await _wait(0.3)
	check(h.trigger_value() > 0.9 and rad_to_deg(h.ray_dir.angle_to(before)) < 2.0,
		"laser: a pinch bending the finger doesn't swing it (%.2f deg)" % rad_to_deg(h.ray_dir.angle_to(before)))
	_feed(t, open)
	await _wait(0.4)
	check(h.ray_dir.dot(along) > 0.995, "laser: after the pinch it's back along the finger (%.4f)" % h.ray_dir.dot(along))

	# The laser carries the menu by its bar.
	a.menu.open_at(a.camera.global_transform)
	await _wait(0.1)
	var grip: Node3D = null
	for c in a.menu.get_children():
		if c is MeshInstance3D and c.has_method("laser_grab"):
			grip = c
	var at: Vector3 = h.ray_from + h.ray_dir * 0.6
	var mb := Basis.looking_at(h.ray_dir, Vector3.UP)
	a.menu.global_transform = Transform3D(mb, at - mb * grip.position)
	await _wait(0.15)
	check(h._hover != null and h._hover.has_method("laser_grab"), "menu bar: the laser is on it (hovering %s)" % h._hover)
	var pin2 := open.duplicate()
	pin2[5] = Transform3D((pin2[5] as Transform3D).basis, (pin2[10] as Transform3D).origin)
	_feed(t, pin2)
	await _wait(0.1)
	check(h._carry != null, "menu bar: a pinch on it picks the menu up on the laser")
	var m0: Vector3 = a.menu.global_position
	var shift := right * 0.15 + Vector3(0, 0.1, 0)
	_feed(t, _moved(pin2, a.origin.global_transform.basis.inverse() * shift))
	await _wait(0.6)
	var held_pt: Vector3 = h.ray_from + h.ray_dir * h._carry_len
	var bar_on: Vector3 = a.menu.global_transform * grip._grab_local
	var to_eye: Vector3 = (a.camera.global_position - a.menu.global_position).normalized()
	check(bar_on.distance_to(held_pt) < 0.02 and (a.menu.global_position - m0).dot(right) > 0.1,
		"menu bar: the menu follows the laser (%.3f m moved, the spot taken %.3f m off it)" % [(a.menu.global_position - m0).dot(right), bar_on.distance_to(held_pt)])
	check(a.menu.global_basis.z.normalized().dot(to_eye) > 0.97 and absf(a.menu.global_basis.x.y) < 0.01,
		"menu bar: carried, it faces the eyes (%.3f), upright" % a.menu.global_basis.z.normalized().dot(to_eye))
	var m1: Vector3 = a.menu.global_position
	_feed(t, _moved(open, a.origin.global_transform.basis.inverse() * shift))
	await _wait(0.2)
	_feed(t, open)
	await _wait(0.3)
	check(h._carry == null and a.menu.global_position.distance_to(m1) < 0.01, "menu bar: letting go of the pinch leaves it there")
	a.menu.close()
	await _wait(0.1)

	# Range grab: off at first; on, half a fist aims and a fist flies the can in.
	check(a.range_grab == false, "range grab: off by default")
	var pr: Node = a.modules["pr"]
	var can: Node3D = null
	for p: Node in pr.props:
		if p.kind == "can" and p.visible:
			can = p
			break
	var spot := Transform3D(Basis(), h.global_position - h.global_basis.z * 2.0)
	can.freeze = true
	can.global_transform = spot
	can.target = spot
	await _wait(0.1)
	var half := open.duplicate()
	var fist := open.duplicate()
	var palm: Vector3 = (open[0] as Transform3D).origin
	for j: int in [15, 20, 25]:
		var p: Vector3 = (open[j] as Transform3D).origin
		half[j] = Transform3D((open[j] as Transform3D).basis, palm + (p - palm).normalized() * 0.074)
		fist[j] = Transform3D((open[j] as Transform3D).basis, palm + Vector3(0, -0.02, 0))
	fist[5] = Transform3D((fist[5] as Transform3D).basis, (fist[10] as Transform3D).origin)
	_feed(t, fist)
	await _wait(0.2)
	check(h.held == null, "range grab: off, a fist at nothing holds nothing")
	_feed(t, open)
	await _wait(0.2)
	a.range_grab = true
	_feed(t, half)
	await _wait(0.2)
	check(h._aim_target == can and h._aim_glow.visible and h._aim_line.visible, "range grab: half a fist aims at the can (grip %.2f)" % h.grip_value())
	var d0: float = can.global_position.distance_to(h.grab_point())
	_feed(t, fist)
	await _wait(0.06)
	var d_mid: float = can.global_position.distance_to(h.grab_point())
	check(h.held == can and can.hand == h and not h._aim_glow.visible, "range grab: a fist grabs it from %.2f m" % d0)
	check(d_mid > 0.2 and d_mid < d0 - 0.3, "range grab: it flies in (%.2f m to go after 0.06 s)" % d_mid)
	await _wait(0.5)
	var d1: float = can.global_position.distance_to(h.grab_point())
	check(d1 < 0.12 and can.owner_slot == a.me(), "range grab: it's in the hand (%.3f m from the palm), and Alice's" % d1)
	if b:
		var bc: Node3D = b.modules["pr"].props[can.index]
		check(bc.remote_held and bc.owner_slot == a.my_slot and bc.global_position.distance_to(can.global_position) < 0.1,
			"range grab: Bob sees Alice holding it (%.3f m off)" % bc.global_position.distance_to(can.global_position))
	_feed(t, open)
	await _wait(0.2)
	check(h.held == null and can.hand == null, "range grab: opening the hand lets go")
	a.range_grab = false
	t.has_tracking_data = false
	await _wait(0.1)
	h.fake_tracker = null


func _moved(joints: Array, by: Vector3) -> Array:
	var out := []
	for tf: Transform3D in joints:
		out.append(tf.translated(by))
	return out


## Puts a hand model's wrist joint (the OpenXR way) at `wrist`.
## The menu's Tune page (whatever is on offer put aside): with nothing offered it says so;
## numbers a script offers (here a probe's
## eleven) are listed; + , a slider and Reset change a value (as a laser would press and drag
## them); the rows past six scroll; the bar under the menu carries it; and the guests' leg
## settings still move them. Then Settings > Hand moving: off, a bare hand's pinch-drag doesn't
## start.
func _test_tune(a: Main) -> void:
	a.travel("Hot Tub")   # (the guests pose only with someone near)
	await _wait(0.3)
	a.menu.open_at(a.camera.global_transform)
	# The page's own workings, on a probe's numbers alone (what's on offer put aside).
	var saved_entries: Array[Dictionary] = a.tune.entries.duplicate()
	var saved_actions: Array[Dictionary] = a.tune.actions.duplicate()
	a.tune.entries.clear()
	a.tune.actions.clear()
	a.tune.version += 1
	a.menu.show_page("Tune")
	var empty: bool = a.menu._tune._ui.is_empty() and a.menu._tune.info.text.begins_with("Nothing to tune")
	check(empty, "tune page: with nothing on offer, it says so")
	var probe := TuneProbe.new()
	a.add_child(probe)
	for i in 11:
		a.tune.add("Test", "Value %d" % i, probe, "V%d" % i, 0.0, 1.0, 0.01)
	await _wait(0.1)
	a.menu.show_page("Tune")
	var row: Array = a.menu._tune._ui[10]
	a.menu._tune._set_scroll(a.menu._tune._most())   # (the last row)
	for c: Node in (row[3] as Node).get_children():
		if c.has_method("get_text") and c.get_text() == "+":
			c.press()
	var stepped: float = probe.V10
	var slider: Node3D = row[1]
	slider.drag_to(slider.global_transform * Vector3(0.5, 0, 0))   # past its right end
	var top: float = probe.V10
	var shown: String = (row[2] as Label3D).text
	(row[4] as Node).press()
	check(is_equal_approx(stepped, 0.51) and is_equal_approx(top, 1.0) and shown == "1.00" and is_equal_approx(probe.V10, 0.5),
		"tune page: + steps (0.50 to %.2f), the slider's end gives its top (%.2f, shown %s), Reset goes back (%.2f)" % [stepped, top, shown, probe.V10])
	# Scrolling: eleven rows, six shown.
	var shown_rows := func() -> Array:
		var out := []
		for i in a.menu._tune._ui.size():
			if (a.menu._tune._ui[i][3] as Node3D).visible:
				out.append(i)
		return out
	var n: int = a.menu._tune._ui.size()
	a.menu._tune._set_scroll(0)
	var first: Array = shown_rows.call()
	a.menu._tune._down.press()
	var after_down: Array = shown_rows.call()
	var bar: Node3D = a.menu._tune._bar
	bar.drag_to(bar.global_transform * Vector3(-1.0, 0, 0))   # past its bottom end
	var at_bottom: Array = shown_rows.call()
	check(n == 11 and first == [0, 1, 2, 3, 4, 5] and after_down == [1, 2, 3, 4, 5, 6] and at_bottom == [5, 6, 7, 8, 9, 10]
			and not a.menu._tune._down.enabled,
		"tune page: %d rows scroll six at a time (%s, v: %s, the bar at its bottom: %s)" % [n, first, after_down, at_bottom])
	# The guests' leg settings (hot_tub_guest.gd) still move them.
	var g1: Node3D = a.modules["ht"].guest
	var foot0: Vector3 = g1._wpos("L_Foot")
	var knee0: float = g1.LEFT_KNEE
	g1.LEFT_KNEE = knee0 - 30.0
	await _wait(0.2)
	var foot_moved: float = g1._wpos("L_Foot").distance_to(foot0)
	g1.LEFT_KNEE = knee0
	check(foot_moved > 0.08, "guest legs: the bather's knee setting moves her foot (%.3f m)" % foot_moved)
	# The grab bar: a hand that grabs it carries the menu, upright, and leaves it where it lets go.
	var grip: Node3D = null
	for c: Node in a.menu.get_children():
		if c.is_in_group("grabbable"):
			grip = c
	var hand := Node3D.new()
	a.add_child(hand)
	hand.global_transform = Transform3D(Basis(Vector3.FORWARD, 0.4), grip.global_position)   # rolled a little
	var near: float = grip.grab_distance(grip.global_transform * Vector3(0.1, 0.01, 0))
	var menu0: Vector3 = a.menu.global_position
	grip.on_grab(hand)
	hand.global_position += Vector3(0.3, 0.2, 0)
	await _wait(0.1)
	grip.on_release(hand)
	hand.global_position += Vector3(0.5, 0, 0)
	await _wait(0.1)
	var moved: Vector3 = a.menu.global_position - menu0
	var upright: float = a.menu.global_basis.x.y
	check(near < 0.02 and moved.distance_to(Vector3(0.3, 0.2, 0)) < 0.005 and absf(upright) < 0.001,
		"menu grab bar: grabbed it carries the menu (moved %s), kept upright (%.3f), and lets go" % [moved, upright])
	hand.queue_free()
	for i in 11:
		a.tune.remove(probe, "V%d" % i)
	probe.queue_free()
	a.tune.entries.assign(saved_entries)
	a.tune.actions.assign(saved_actions)
	a.tune.version += 1
	# Settings > Hand moving: Off from its button; then a bare hand's pinch starts no drag.
	a.menu.show_page("Settings")
	(a.menu._hand_move_buttons[1] as Node).press()
	var off: bool = not a.hand_moving and a.menu._hand_move_buttons[1].active
	var h: Node = a.hands[0]
	if h._local.size() < XRHandTracker.HAND_JOINT_MAX:   # (no tracked joints yet: a still hand)
		h._local.resize(XRHandTracker.HAND_JOINT_MAX)
		h._local.fill(Transform3D.IDENTITY)
	h._start_drag()
	var dragging_off: bool = h._drag
	h._end_drag()
	(a.menu._hand_move_buttons[0] as Node).press()
	h._start_drag()
	var dragging_on: bool = h._drag
	h._end_drag()
	check(off and not dragging_off and dragging_on and a.hand_moving,
		"settings: Hand moving off stops a bare hand's pinch-drag (off %s, drag off %s, drag on %s)" % [off, dragging_off, dragging_on])
	a.menu.close()


## The Debug page (debug.gd, perf_overlay.gd): switches hide and restore their things on Alice's
## headset only, a later puff of smoke is hidden too, and the performance monitor measures.
func _test_debug(a: Main, b: Main) -> void:
	var dbg := a.debug
	var far: float = dbg.FAR
	var fire_parts := []
	for f in a.get_tree().get_nodes_in_group("dbg_fire"):
		if a.is_ancestor_of(f):
			fire_parts.append(f)
	var hidden := func(n: Node) -> bool:
		if n is GeometryInstance3D:
			return (n as GeometryInstance3D).visibility_range_begin >= far
		return (n as Light3D).distance_fade_enabled and (n as Light3D).distance_fade_begin == 0.0
	var all_hidden := func(list: Array) -> bool:
		for n in list:
			if not hidden.call(n):
				return false
		return not list.is_empty()
	var none_hidden := func(list: Array) -> bool:
		for n in list:
			if hidden.call(n):
				return false
		return true
	var culled := a.room_cull.hidden_count
	var cull_layers := _drawn(a.mansion)
	# Fires: from the menu's Debug page, as a player would.
	a.menu.open_at(a.camera.global_transform)
	a.menu.show_page("Debug")
	(a.menu._switch_buttons["fires"] as Node).press()
	var bob_parts := []
	for f in b.get_tree().get_nodes_in_group("dbg_fire"):
		if b.is_ancestor_of(f):
			bob_parts.append(f)
	check(not dbg.on["fires"] and fire_parts.size() >= 12 and all_hidden.call(fire_parts) and none_hidden.call(bob_parts),
		"debug: Fires off hides every flame, spark, glow and fire light (%d) for Alice only" % fire_parts.size())
	dbg.set_switch("fires", true)
	check(none_hidden.call(fire_parts) and (fire_parts[0] as GeometryInstance3D).visibility_range_begin == 0.0, "debug: Fires on brings them all back")
	# Lights: every lamp and fire light, never the sun; overlapping switches undo cleanly.
	var lights := []
	for l in a.find_children("*", "Light3D", true, false):
		if not l is DirectionalLight3D:
			lights.append(l)
	dbg.set_switch("lights", false)
	dbg.set_switch("fires", false)
	check(all_hidden.call(lights) and not a.sun.distance_fade_enabled, "debug: Lamps off fades out all %d lights but not the sun" % lights.size())
	dbg.set_switch("lights", true)
	var fire_lights := lights.filter(func(l: Node) -> bool: return l.is_in_group("dbg_fire"))
	check(all_hidden.call(fire_lights) and none_hidden.call(lights.filter(func(l: Node) -> bool: return not l.is_in_group("dbg_fire"))),
		"debug: Lamps back on, the fire lights stay off with Fires")
	dbg.set_switch("fires", true)
	check(none_hidden.call(lights), "debug: and come back with Fires")
	# String lights and glow halos overlap on the string lights' glows.
	var sl: Array = a.mansion.string_lights
	dbg.set_switch("string_lights", false)
	dbg.set_switch("halos", false)
	dbg.set_switch("halos", true)
	var still: bool = all_hidden.call(sl)
	dbg.set_switch("string_lights", true)
	check(still and none_hidden.call(sl), "debug: String lights hide bulbs, glows and lights; Glow halos back on doesn't show them early")
	# Smoke: the tub's steam now, and a hookah puff made while it's off.
	dbg.set_switch("smoke", false)
	a.modules["hk"].puff(Vector3(0, 7.5, 9.0), Vector3.RIGHT, 0.5)
	await _wait(0.1)
	var smoke := []
	for s in a.get_tree().get_nodes_in_group("dbg_smoke"):
		if a.is_ancestor_of(s):
			smoke.append(s)
	check(smoke.size() >= 4 and all_hidden.call(smoke), "debug: Smoke off hides steam, fire smoke and a later hookah puff (%d)" % smoke.size())
	dbg.set_switch("smoke", true)
	check(none_hidden.call(smoke), "debug: Smoke on shows them again")
	# Guests (out for both), bartenders, pool, live art, tub refraction, MSAA.
	var aht: Node = a.modules["ht"]
	var bht: Node = b.modules["ht"]
	var was_out: bool = aht.guests_on
	# Live art, in the Grand Hall (where its artworks are live). Headless runs can't bake the
	# stills, so only artworks with one can switch (the dbg_fireplace_off screenshot shows it).
	var baked := 0
	for art: Array in a.mansion._art:
		baked += 1 if art[2] != null else 0
	var live: int = a.mansion.art_counts().x
	dbg.set_switch("art", false)
	await _wait(0.1)
	var stills: bool = a.mansion.art_still and a.mansion.art_counts().x == a.mansion._art.size() - baked
	dbg.set_switch("art", true)
	await _wait(0.1)
	check(stills and not a.mansion.art_still and a.mansion.art_counts().x == live,
		"debug: Live art off shows the stills (%d baked here), on brings back the %d live ones" % [baked, live])
	aht.set_guests(true)
	bht.set_guests(true)
	var bartender_meshes := []
	for k: String in ["bt", "bt2"]:
		bartender_meshes.append_array(a.modules[k].visual().find_children("*", "GeometryInstance3D", true, false))
	var msaa_was: int = a.get_viewport().msaa_3d
	dbg.set_switch("guests", false)
	dbg.set_switch("bartenders", false)
	dbg.set_switch("pool", false)
	dbg.set_switch("tub_refract", false)
	dbg.set_switch("msaa", false)
	a.place_at(Vector3(7.4, 0, 26.0), -PI / 2)   # on the deck: refracting water but for the switch
	await _wait(0.3)
	var guests_hidden: bool = not aht.guest.visible and not aht.guest2.visible and not aht.guest3.visible and aht.guest.process_mode == Node.PROCESS_MODE_DISABLED
	check(guests_hidden and aht.guests_on and bht.guest.visible, "debug: Tub guests off hides them for Alice only (still out for Bob)")
	check(bartender_meshes.size() >= 2 and all_hidden.call(bartender_meshes), "debug: Bartenders off hides both (%d meshes)" % bartender_meshes.size())
	check(all_hidden.call(_visuals(a.mansion.pool_nodes)), "debug: Pool water off hides the water, floats and its light")
	check(aht._water.material_override == aht._water_mats[0], "debug: Tub refraction off keeps the see-through water on the deck")
	check(a.get_viewport().msaa_3d == Viewport.MSAA_DISABLED, "debug: MSAA off")
	for k: String in ["guests", "bartenders", "pool", "tub_refract"]:
		dbg.set_switch(k, true)
	dbg.set_msaa(dbg.msaa_default)
	await _wait(0.3)
	check(aht.guest.visible and aht.guest3.visible and aht.guest.process_mode == Node.PROCESS_MODE_INHERIT and none_hidden.call(bartender_meshes)
		and none_hidden.call(_visuals(a.mansion.pool_nodes)) and aht._water.material_override == aht._water_mats[1] and a.get_viewport().msaa_3d == msaa_was,
		"debug: all back on: guests, bartenders, pool, refraction and MSAA return")
	# Splashes off: a splash makes no spray for Alice (no particles at all), she still hears it,
	# and Bob still sees it; back on, she sees the next one.
	var apl: Node = a.modules["pl"]
	var bpl: Node = b.modules["pl"]
	var count_particles := func(m: Main) -> int: return m.find_children("*", "GPUParticles3D", true, false).size()
	dbg.set_switch("splashes", false)
	var parts_before: int = count_particles.call(a)
	var a_sprays: int = apl.sprays
	var b_sprays: int = bpl.sprays
	apl.enter(Vector3(5.0, Mansion.WATER_Y, 15.0), 6.0)
	await _wait(0.5)
	check(apl.sprays == a_sprays and count_particles.call(a) == parts_before and apl._snd.playing and bpl.sprays == b_sprays + 1,
		"debug: Splashes off: no spray for Alice (heard, not seen), Bob still sees it")
	dbg.set_switch("splashes", true)
	apl.splash(Vector3(5.0, Mansion.WATER_Y, 15.0), 0.5)
	check(apl.sprays == a_sprays + 1 and count_particles.call(a) > parts_before, "debug: Splashes on: the spray is back")
	# The MSAA button steps through the levels: 4x, 8x, off, 2x, 4x.
	dbg.set_msaa(Viewport.MSAA_4X)   # (the menu is still open on the Debug page)
	var aa_btn: Node = a.menu._switch_buttons["msaa"]
	var seen := []
	var texts := []
	for i in 4:
		aa_btn.press()
		seen.append(a.get_viewport().msaa_3d)
		texts.append(aa_btn.get_text())
	check(seen == [Viewport.MSAA_8X, Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X] and dbg.on["msaa"]
		and texts == ["MSAA: 8x", "MSAA: OFF", "MSAA: 2x", "MSAA: 4x"],
		"debug: the MSAA button steps 4x, 8x, off, 2x, 4x (%s)" % [texts])
	dbg.set_msaa(Viewport.MSAA_2X)
	dbg.set_switch("msaa", false)
	var aa_off: bool = a.get_viewport().msaa_3d == Viewport.MSAA_DISABLED and not dbg.on["msaa"]
	dbg.set_switch("msaa", true)
	check(aa_off and a.get_viewport().msaa_3d != Viewport.MSAA_DISABLED and dbg.on["msaa"]
		and b.debug.msaa == b.debug.msaa_default and b.get_viewport().msaa_3d == b.debug.msaa_default,"debug: MSAA switched off and on, Bob's untouched")
	dbg.set_msaa(dbg.msaa_default)
	# Facade detail: the carving goes, the stone skin (and the doorway) stays.
	var skin_ok: bool = a.mansion.facade_detail.all(func(g: GeometryInstance3D) -> bool: return g.material_override != Facade.stone)
	dbg.set_switch("facade", false)
	check(a.mansion.facade_detail.size() >= 4 and skin_ok and all_hidden.call(a.mansion.facade_detail) and none_hidden.call(b.mansion.facade_detail),
		"debug: Facade detail off hides its carving for Alice only (%d meshes), not the stone" % a.mansion.facade_detail.size())
	dbg.set_switch("facade", true)
	check(none_hidden.call(a.mansion.facade_detail), "debug: Facade detail on brings it back")
	aht.set_guests(was_out)
	bht.set_guests(was_out)
	# The switches never touch the culling's layers.
	a.place_at(Vector3(0, 0, 2.0), 0.0)
	await _wait(0.3)
	check(a.room_cull.hidden_count == culled and _drawn(a.mansion) == cull_layers, "debug: the culling is just as it was (%d hidden)" % culled)
	var bob_all_on := true
	for k: String in b.debug.on:
		bob_all_on = bob_all_on and (b.debug.on[k] or k == "msaa")   # msaa: its level is checked above
	check(bob_all_on and dbg.hidden_counts() == Vector2i.ZERO, "debug: nothing left hidden, and Bob's switches never moved")
	# The performance monitor.
	(a.menu._perf_buttons[0] as Node).press()
	await _wait(0.8)
	var txt: String = a.perf._label.text
	check(a.perf_monitor and a.perf.visible and a.perf.fps > 0.0 and txt.contains("fps") and a.perf._fps_hist.size() >= 2,
		"debug: the performance monitor shows the frame rate and resolution (%s)" % txt.replace("\n", " | "))
	var perf_btn: Node = a.menu._perf_buttons[0]
	var on_text: String = perf_btn.get_text()
	perf_btn.press()
	check(not a.perf.visible and a.perf.process_mode == Node.PROCESS_MODE_DISABLED and on_text == "Perf monitor: on"
		and perf_btn.get_text() == "Perf monitor: off", "debug: and the same button turns it off")
	# Refresh rate: the headset's to choose, so here (no headset) its buttons are off and asking
	# changes nothing.
	var ticks := Engine.physics_ticks_per_second
	var rate_btns: Array = a.menu._rate_buttons
	var none_enabled := rate_btns.size() == 3 and rate_btns.all(func(btn: Node) -> bool: return not btn.enabled)
	check(none_enabled and not (rate_btns[2] as Node).press() and not dbg.set_refresh_rate(120.0)
		and Engine.physics_ticks_per_second == ticks and dbg.refresh_rate == 0.0,
		"debug: Refresh rate is the headset's: without one its buttons are off and nothing changes")
	a.menu.close()


## The meshes and lights in some nodes and under them.
## The backyard games: the stand's choice is shared (the cornhole put away), a pong ball dropped
## into a cup sinks it for both, and New game from either stand racks the cups again.
func _test_lawn(a: Main, b: Main) -> void:
	var al: Node = a.modules["lg"]
	var bl: Node = b.modules["lg"]
	var bpr: Node = b.modules["pr"]
	bl._buttons[3].on_press.call()
	await _wait(0.6)
	check(al.active == 3 and bl.active == 3, "lawn: Bob picks beer pong at the stand, Alice's lane switches too")
	check(not bpr.props_of("bag")[0].visible and not a.modules["pr"].props_of("bag")[0].visible, "lawn: the cornhole bags are put away on both")
	var ag: Node = al.games[3]
	var bg: Node = bl.games[3]
	var ah := _hand(a)
	var ball: Node3D = ag.things[0]
	ah.global_position = ball.global_position
	a.try_grab(ah)
	check(ah.held == ball, "lawn: Alice grabbed a pong ball")
	var cup: Vector3 = ag._cup_pos[1][9]
	ah.global_position = cup + Vector3(0, 0.35, 0)
	await _wait(0.3)
	ah.velocity = Vector3.ZERO
	a.release(ah)
	await _wait(1.2)
	check(not ag._alive[1][9] and not bg._alive[1][9], "lawn: the cup Alice sank is gone for both")
	check(bg.total_text(1) == "9", "lawn: Bob's board: " + str(bg.board()))
	bl._command("new")
	await _wait(0.8)
	check(ag._alive[1][9] and bg._alive[1][9], "lawn: New game from Bob's stand racks the cups again for both")
	al._choose(0)
	await _wait(0.6)
	check(bl.active == 0 and bpr.props_of("bag")[0].visible, "lawn: back to cornhole, the bags are out again for Bob")
	ah.queue_free()


func _visuals(nodes: Array) -> Array:
	var out := []
	for n: Node in nodes:
		for x: Node in [n] + n.find_children("*", "", true, false):
			if x is GeometryInstance3D or x is Light3D:
				out.append(x)
	return out


func _place_wrist(h: Node3D, wrist: Transform3D) -> void:
	h.root.top_level = true
	h.root.global_transform = wrist * h._wrist_frame.affine_inverse()


## A hand model's bones as the 26 OpenXR joints (palm first) in `o`'s space. Their orientations
## are deliberately meaningless (turned half a turn from the hand): the hands must go by the
## joints' positions alone (trusting the Quest's wrist axes once put the hand upside down).
func _joints_of(h: Node3D, o: Node3D) -> Array:
	var inv := o.global_transform.affine_inverse()
	var sk: Skeleton3D = h.skeleton
	var wb: Basis = Basis(Vector3.FORWARD, PI) * h.root.global_basis.orthonormalized() * h._wrist_frame.basis
	var out := []
	for j in 26:
		var bone := 25 if j == 0 else j - 1
		out.append(inv * Transform3D(wb, sk.global_transform * sk.get_bone_global_pose(bone).origin))
	return out


func _feed(t: XRHandTracker, joints: Array) -> void:
	var f := XRHandTracker.HAND_JOINT_FLAG_POSITION_VALID | XRHandTracker.HAND_JOINT_FLAG_ORIENTATION_VALID \
		| XRHandTracker.HAND_JOINT_FLAG_POSITION_TRACKED | XRHandTracker.HAND_JOINT_FLAG_ORIENTATION_TRACKED
	for j in joints.size():
		t.set_hand_joint_transform(j, joints[j])
		t.set_hand_joint_flags(j, f)


## [visuals under root, how many of them are drawn (layers not 0)].
func _drawn(root: Node) -> Vector2i:
	var n := Vector2i.ZERO
	for v in root.find_children("*", "GeometryInstance3D", true, false):
		n.x += 1
		if (v as GeometryInstance3D).layers != 0:
			n.y += 1
	return n


func check(ok: bool, what: String) -> void:
	if ok:
		passed += 1
		print("PASS  ", what)
	else:
		failed += 1
		print("FAIL  ", what)


## World positions of a hot tub guest's skinned vertices whose strongest bone is bone (or, unless
## only, one of the bones under it), skinned on the CPU from her current pose.
func _verts(g: Node3D, bone: String, only := false) -> Array[Vector3]:
	var sk: Skeleton3D = g._sk
	var root_b: int = g._b[bone]
	var out: Array[Vector3] = []
	for mi: MeshInstance3D in g.find_children("*", "MeshInstance3D", true, false):
		if mi.skin == null or not mi.visible:
			continue
		var skin := mi.skin
		var mats: Array[Transform3D] = []
		var bidx: Array[int] = []
		for i in skin.get_bind_count():
			var b := skin.get_bind_bone(i)
			if b < 0:
				b = sk.find_bone(skin.get_bind_name(i))
			bidx.append(b)
			mats.append(sk.global_transform * sk.get_bone_global_pose(b) * skin.get_bind_pose(i))
		for si in mi.mesh.get_surface_count():
			var a := mi.mesh.surface_get_arrays(si)
			var vs: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
			var bs: PackedInt32Array = a[Mesh.ARRAY_BONES]
			var ws: PackedFloat32Array = a[Mesh.ARRAY_WEIGHTS]
			if bs.is_empty():
				continue
			var k := bs.size() / vs.size()
			for vi in vs.size():
				var best := 0
				for j in k:
					if ws[vi * k + j] > ws[vi * k + best]:
						best = j
				var db := bidx[bs[vi * k + best]]
				var ok := db == root_b
				var p := sk.get_bone_parent(db)
				while not only and not ok and p >= 0:
					ok = p == root_b
					p = sk.get_bone_parent(p)
				if not ok:
					continue
				var w := Vector3.ZERO
				for j in k:
					if ws[vi * k + j] > 0.0:
						w += (mats[bs[vi * k + j]] * vs[vi]) * ws[vi * k + j]
				out.append(w)
	return out


## How deep a guest's hand sinks into her thigh (negative: the gap): for each hand vertex, the
## thigh's surface radius about its bone in that vertex's direction, less the vertex's own.
func _into_thigh(g: Node3D, side: String) -> float:
	var a: Vector3 = g._wpos(side + "Thigh")
	var ax: Vector3 = (g._wpos(side + "Calf") - a).normalized()
	var thigh := _verts(g, side + "Thigh", true)
	var worst := -INF
	for h: Vector3 in _verts(g, side + "Hand"):
		var t := (h - a).dot(ax)
		var rv := (h - a) - ax * t
		var surf := 0.0
		for v: Vector3 in thigh:
			var tt := (v - a).dot(ax)
			var r2 := (v - a) - ax * tt
			if absf(tt - t) < 0.015 and r2.normalized().dot(rv.normalized()) > 0.97:
				surf = maxf(surf, r2.length())
		if surf > 0.0:
			worst = maxf(worst, surf - rv.length())
	return worst


## A bundled MP3 with its own tags taken off.
func _bare_mp3() -> PackedByteArray:
	var raw := FileAccess.get_file_as_bytes("res://music/Hep Cats.mp3")
	if raw.size() > 10 and raw[0] == 0x49 and raw[1] == 0x44 and raw[2] == 0x33:
		raw = raw.slice(10 + (((raw[6] & 0x7F) << 21) | ((raw[7] & 0x7F) << 14) | ((raw[8] & 0x7F) << 7) | (raw[9] & 0x7F)))
	if raw.size() > 128 and raw.slice(raw.size() - 128, raw.size() - 125).get_string_from_ascii() == "TAG":
		raw = raw.slice(0, raw.size() - 128)
	return raw


static func _be32(n: int) -> PackedByteArray:
	return PackedByteArray([(n >> 24) & 0xFF, (n >> 16) & 0xFF, (n >> 8) & 0xFF, n & 0xFF])


## An ID3v2.3 tag: title, artist and album in UTF-16, and a front cover.
static func _id3(title: String, artist: String, album: String, cover: PackedByteArray) -> PackedByteArray:
	var frames := PackedByteArray()
	for f: Array in [["TIT2", title], ["TPE1", artist], ["TALB", album]]:
		var body := PackedByteArray([1, 0xFF, 0xFE]) + (f[1] as String).to_utf16_buffer()
		frames += (f[0] as String).to_ascii_buffer() + _be32(body.size()) + PackedByteArray([0, 0]) + body
	var pic := PackedByteArray([0]) + "image/png".to_ascii_buffer() + PackedByteArray([0, 3, 0]) + cover
	frames += "APIC".to_ascii_buffer() + _be32(pic.size()) + PackedByteArray([0, 0]) + pic
	var n := frames.size()
	return "ID3".to_ascii_buffer() + PackedByteArray([3, 0, 0, (n >> 21) & 0x7F, (n >> 14) & 0x7F, (n >> 7) & 0x7F, n & 0x7F]) + frames


func _test_music_dir() -> String:
	return ProjectSettings.globalize_path("user://test_music")


func _clear_test_music() -> void:
	var dir := _test_music_dir()
	for f: String in ["tagged.mp3", "Folder Artist/Folder Album/02 - Other Name.mp3"]:
		DirAccess.remove_absolute(dir.path_join(f))
	for d: String in ["Folder Artist/Folder Album", "Folder Artist", ""]:
		DirAccess.remove_absolute(dir.path_join(d))


func _scan(jb: Node, dir: String) -> void:
	jb.music_dirs = [dir]
	jb.rescan()
	for i in 40:
		await _wait(0.1)
		if not jb.scanning:
			return


## Waits until jb is playing (hearing) the song titled t.
func _hearing(jb: Node, t: String) -> bool:
	for i in 60:
		if jb._now_stream != null and jb._player.playing and str(jb.current.get("ti", "")) == t:
			return true
		await _wait(0.2)
	return false


## Own music: a guest's and the host's own songs (one tagged with a cover, one named by its
## folders) are found, searched, sent through the relay and queued; album art from the file.
func _test_own_music(a: Main, b: Main) -> void:
	var hj: Node = (a if a.is_host() else b).modules["jb"]
	var gj: Node = (b if a.is_host() else a).modules["jb"]
	var dir := _test_music_dir()
	_clear_test_music()
	DirAccess.make_dir_recursive_absolute(dir.path_join("Folder Artist/Folder Album"))
	var mp3 := _bare_mp3()
	var red := Image.create(64, 64, false, Image.FORMAT_RGB8)
	red.fill(Color(1, 0, 0))
	var tagged := _id3("Test Song", "Test Artist", "Test Album", red.save_png_to_buffer()) + mp3
	FileAccess.open(dir.path_join("tagged.mp3"), FileAccess.WRITE).store_buffer(tagged)
	FileAccess.open(dir.path_join("Folder Artist/Folder Album/02 - Other Name.mp3"), FileAccess.WRITE).store_buffer(mp3)
	await _scan(hj, dir)
	var names: Array = hj.library.map(func(s: Dictionary) -> String: return "%s|%s|%s" % [s.ar, s.al, s.ti])
	check(names.size() == 2 and "Test Artist|Test Album|Test Song" in names and "Folder Artist|Folder Album|Other Name" in names,
		"own music: found in folders, named from tags or folders %s" % [names])
	var counts := [hj.search("test art").size(), hj.search("OTHER").size(), hj.search("hep cats").size(), hj.search("test folder").size(), hj.search("").size()]
	check(counts == [1, 1, 1, 0, 16], "own music: search by title, artist or album, every word must match %s" % [counts])
	# The host plays the tagged song: the guest gets it through the relay and joins in.
	hj.share.rate = 8.0 * 1024 * 1024
	gj.share.rate = 8.0 * 1024 * 1024
	hj.play_entry(hj.entry_for(hj.search("test song")[0]))
	var heard: bool = await _hearing(gj, "Test Song")
	var got: int = (gj._now_stream as AudioStreamMP3).data.size() if gj._now_stream is AudioStreamMP3 else 0
	check(heard and got == tagged.size(), "own music: the guest is sent the host's song (%d of %d bytes) and plays it" % [got, tagged.size()])
	check(hj.source_text() == "From your music, playing for everyone" and gj.source_text().begins_with("From "),
		"own music: both say where it's from (%s / %s)" % [hj.source_text(), gj.source_text()])
	await _wait(0.6)
	var px: Color = hj.art.image.get_pixel(128, 128) if hj.art.image else Color.BLACK
	check(hj.art.source == "file" and gj.art.source == "file" and px.r > 0.9 and px.g < 0.1,
		"album art: the cover in the file shows, for both (%s, %s, %s)" % [hj.art.source, gj.art.source, px])
	# A full state (sent when someone joins) doesn't restart the song for those who have it.
	var pos: float = gj._player.get_playback_position()
	gj.handle(JSON.parse_string(JSON.stringify(hj.full_state())), 0)
	check(gj._player.playing and gj._player.get_playback_position() >= pos, "own music: a full state doesn't restart it")
	# The queue: the guest queues a bundled song, the host keeps it, Skip plays it for both.
	gj.enqueue(gj.bundled_entry(4))
	await _wait(0.4)
	check(hj.queue.size() == 1 and gj.queue.size() == 1 and int(hj.queue[0].b) == 4, "queue: the guest's pick is up next for both")
	gj.next_song()
	await _wait(0.4)
	check(hj.queue.is_empty() and gj.queue.is_empty() and int(hj.current.b) == 4 and int(gj.current.b) == 4 and gj.playing,
		"queue: Skip plays it for both")
	# The guest's own song: the host gets it; when it ends the guest tells the host, who plays
	# the next in the queue.
	await _scan(gj, dir)
	gj.play_entry(gj.entry_for(gj.search("other name")[0]))
	heard = await _hearing(hj, "Other Name")
	check(heard and hj.status_text().contains("Other Name"), "own music: the host is sent the guest's song: %s" % hj.status_text())
	hj.enqueue(hj.bundled_entry(7))
	await _wait(0.4)
	gj._on_finished()
	await _wait(0.5)
	check(int(hj.current.b) == 7 and int(gj.current.b) == 7 and hj.queue.is_empty(), "queue: the guest's song ends, the host plays the next")
	# The menu's Songs page: type a search, queue a result, take it out again.
	var m: Node = (a if a.is_host() else b).menu
	# Nothing hidden may catch the lasers: the typing pane's keys were made while it was hidden,
	# and once stayed on LAYER_UI unseen over the results, so the laser vanished on "+ Q".
	m.open_library(m.main.camera.global_transform)
	var blocking := _hidden_ui(m)
	check(blocking.is_empty(), "songs page: no hidden button can catch the laser (%d: %s)" % [blocking.size(), ", ".join(blocking.slice(0, 5))])
	m.open_library(m.main.camera.global_transform, true)
	for c in "FOLDER":
		m._on_search_key(c)
	var first: String = (m._typed_rows[0][0] as Node).get_text()
	var pressed: bool = (m._typed_rows[0][1] as Node).press()
	await _wait(0.4)
	check(m._results.size() == 1 and first.contains("Other Name") and pressed and gj.queue.size() == 1 and str(gj.queue[0].ti) == "Other Name",
		"songs page: a typed search finds it and + Queue reaches the guest (%s)" % first)
	m._set_typing(false)
	var removed: bool = (m._queue_rows[0][1] as Node).press()
	await _wait(0.4)
	check(removed and gj.queue.is_empty(), "songs page: x takes it out of the queue")
	# The A-Z strip: everything listed in order, F jumps to Folder Artist, T to Test Artist,
	# and a letter no one's filed under is dimmed.
	m._on_search_key("CLR")
	var keys: Array = m._results.map(func(r: Dictionary) -> String: return str(r.k))
	var in_order := keys.size() == 16
	for i in keys.size() - 1:
		in_order = in_order and keys[i] <= keys[i + 1]
	var f_btn: Node = m._letter_buttons[m.LETTERS.find("F")]
	f_btn.press()
	var at_f: String = (m._result_rows[0][0] as Node).get_text()
	(m._letter_buttons[m.LETTERS.find("T")] as Node).press()
	var at_t: String = (m._result_rows[0][0] as Node).get_text()
	var q_btn: Node = m._letter_buttons[m.LETTERS.find("Q")]
	check(in_order and at_f.begins_with("Folder Artist") and at_t.begins_with("Test Artist") and f_btn.enabled and not q_btn.enabled,
		"songs page: the A-Z strip jumps to a letter (F: %s, T: %s), dims empty ones, list in order %s" % [at_f, at_t, in_order])
	m.close()
	hj.toggle_play()
	await _wait(0.3)
	check(not gj.playing, "jukebox: Stop stops it for both")


## The laser targets under n that are hidden but still on LAYER_UI (their names or texts).
func _hidden_ui(n: Node) -> PackedStringArray:
	var out := PackedStringArray()
	for c in n.get_children():
		if c is CollisionObject3D and (c as CollisionObject3D).collision_layer & 8 and not (c as Node3D).is_visible_in_tree():
			out.append(str(c.get_text()) if c.has_method("get_text") else str(c.name))
		out.append_array(_hidden_ui(c))
	return out


func _run() -> void:
	var room := "T%d" % (randi() % 1000000)
	var a := _make("Alice", room)
	await _wait(1.0)
	var b := _make("Bob", room)
	for i in 50:
		await _wait(0.2)
		if a.has_friends() and b.has_friends():
			break
	check(a.has_friends() and b.has_friends(), "both joined room %s (slots %d, %d)" % [room, a.my_slot, b.my_slot])
	await _wait(0.5)
	check(a.name_of(b.my_slot) == "Bob" and b.name_of(a.my_slot) == "Alice", "names exchanged")
	var host := a if a.is_host() else b
	var guest := b if host == a else a
	check(host.is_host() and not guest.is_host(), "exactly one host (slot %d)" % host.my_slot)
	# No lit material is left on Godot's default specular, whose half-precision normalize draws
	# black squares on the Quest where a light is right behind a surface (Kit.SAFE_LIGHT).
	var lit := 0
	var unsafe: Array[String] = []
	for g: Node in a.find_children("*", "GeometryInstance3D", true, false):
		for m: Material in Kit.materials_of(g):
			lit += 1
			if Kit.lighting_unsafe(m) and unsafe.size() < 5:
				unsafe.append("%s (%s)" % [g.get_path(), m])
	check(lit > 500 and unsafe.is_empty(), "lighting: none of %d materials can draw the Quest's black squares %s" % [lit, unsafe])

	# Poses.
	a.place_at(Vector3(2.0, 0, 3.0), 0.0)
	await _wait(0.6)
	var seen: Vector3 = b.avatars[a.my_slot].head_position()
	check(seen.distance_to(a.camera.global_position) < 0.05, "Bob sees Alice's head where it is (%s vs %s)" % [seen, a.camera.global_position])
	check(b.friends_whereabouts().contains("Grand Hall"), "whereabouts: " + b.friends_whereabouts())

	await _test_bare_hands(a, b)
	a.place_at(Vector3(2.0, 0, 3.0), 0.0)
	await _wait(0.3)
	await _test_reach(a, b)
	a.place_at(Vector3(2.0, 0, 3.0), 0.0)
	await _wait(0.3)

	# Connect Four: host moves, guest moves through the host, guest can't move twice.
	var hc: Node = host.modules["c4"]
	var gc: Node = guest.modules["c4"]
	hc._on_column(3)
	await _wait(0.4)
	gc._on_column(4)
	await _wait(0.6)
	check(hc.grid[3] == 1 and hc.grid[4] == 2, "c4: host board has both moves")
	check(gc.grid == hc.grid, "c4: boards match")
	gc._on_column(4)
	await _wait(0.6)
	check(hc.grid[4 + 7] == 0, "c4: guest can't move twice in a row")
	hc._on_new_game()
	await _wait(0.4)
	check(not gc.grid.has(1) and not gc.grid.has(2), "c4: new game clears both boards")

	# Air hockey: Bob takes the red mallet, so he simulates the puck on both halves.
	var aa: Node = a.modules["ah"]
	var ba: Node = b.modules["ah"]
	var bh := _hand(b)
	bh.global_position = ba._handles[1].global_position
	b.try_grab(bh)
	check(bh.held == ba._handles[1], "ah: Bob grabbed the red mallet")
	await _wait(0.3)
	check(aa.holder[1] == b.my_slot, "ah: Alice sees Bob holding red")
	bh.global_position = ba.to_global(Vector3(0.3, 0.9, 0.7))
	ba.puck = Vector2(0, 0.4)
	ba.puck_v = Vector2(0.4, -1.5)
	await _wait(0.6)
	check(aa.puck.distance_to(ba.puck) < 0.12, "ah: puck in sync (%s vs %s)" % [aa.puck, ba.puck])
	check(aa.mallets[1].distance_to(Vector2(0.3, 0.7)) < 0.05, "ah: Alice sees Bob's mallet move (%s)" % aa.mallets[1])
	# Alice grabs Bob's mallet: refused.
	var ah := _hand(a)
	ah.global_position = aa._handles[1].global_position
	a.try_grab(ah)
	check(ah.held == null, "ah: can't grab a mallet a friend holds")
	b.release(bh)
	await _wait(0.3)
	check(aa.holder[1] == -1, "ah: release seen")

	# Basketball: Alice grabs ball 0, holds it over the rim and drops it.
	var abb: Node = a.modules["bb"]
	var bbb: Node = b.modules["bb"]
	ah.global_position = abb.balls[0].global_position
	a.try_grab(ah)
	check(ah.held == abb.balls[0], "bb: Alice grabbed ball 0")
	ah.global_position = abb._rim_center + Vector3(0, 0.6, 0)
	await _wait(0.4)
	check(bbb.balls[0].owner_slot == a.my_slot and bbb.balls[0].global_position.distance_to(abb.balls[0].global_position) < 0.15, "bb: Bob sees Alice's ball")
	ah.velocity = Vector3.ZERO
	a.release(ah)
	await _wait(1.5)
	check(int(abb.scores.get(a.my_slot, 0)) == 1, "bb: dropping it through the rim scores (%s)" % [abb.scores])
	check(int(bbb.scores.get(a.my_slot, 0)) == 1, "bb: Bob's scoreboard agrees (%s)" % [bbb.scores])
	check(bbb._board.text.contains("Alice  1"), "bb: board text: " + bbb._board.text.replace("\n", " | "))

	# Voice: μ-law round trip and packets reaching the other side.
	var worst := 0.0
	for x: float in [-0.9, -0.3, -0.01, 0.0, 0.02, 0.25, 0.8]:
		worst = maxf(worst, absf(Voice.ulaw_decode(Voice.ulaw_encode(x)) - x))
	check(worst < 0.03, "voice: μ-law error %.4f" % worst)
	var rate := AudioServer.get_mix_rate()
	var buf := PackedVector2Array()
	for i in int(rate * 0.6):
		var v := 0.3 * sin(TAU * 300.0 * i / rate)
		buf.append(Vector2(v, v))
	a.voice.feed(buf)
	await _wait(0.6)
	check(a.voice.packets_sent >= 8 and b.voice.packets_received == a.voice.packets_sent, "voice: %d sent, %d received" % [a.voice.packets_sent, b.voice.packets_received])
	var quiet := PackedVector2Array()
	quiet.resize(int(rate * 1.5))
	var before: int = a.voice.packets_sent
	a.voice.feed(quiet)
	check(a.voice.packets_sent - before <= 10, "voice: silence mostly not sent (%d packets)" % (a.voice.packets_sent - before))

	# Jukebox.
	a.modules["jb"]._on_play()
	await _wait(0.5)
	check(b.modules["jb"].playing, "jukebox: Bob's starts too")
	check(a.modules["jb"]._streams.get(0) is AudioStreamMP3, "jukebox: bundled song loaded")
	a.modules["jb"]._on_song(3)
	await _wait(0.5)
	check(b.modules["jb"].song == 3 and b.modules["jb"].playing, "jukebox: picking a song plays it for Bob too")

	# Speaker zones: Patio 2, Yard 5, Games Room 4, Lounge 7 (the mantel's 2, the secret room's 4
	# and the jukebox).
	var ajb: Node = a.modules["jb"]
	var bjb: Node = b.modules["jb"]
	check([ajb.speaker_count(0), ajb.speaker_count(1), ajb.speaker_count(2), ajb.speaker_count(3)] == [2, 5, 4, 7],
		"zones: speakers per zone %s" % [[ajb.speaker_count(0), ajb.speaker_count(1), ajb.speaker_count(2), ajb.speaker_count(3)]])
	# The song plays once, on one player, whichever speakers you're near (they were out of step
	# when each had its own).
	var players := ajb.find_children("*", "AudioStreamPlayer3D", true, false).filter(func(n: Node) -> bool: return n.playing)
	check(players.size() == 1 and players[0] == ajb._player, "zones: one player plays the song (%d playing)" % players.size())
	# On the lawn the yard's and the patio's speakers are heard, the games room's and the lounge's not.
	a.place_at(Vector3(0, 0, 28.0), 0.0)
	await _wait(0.4)
	check(ajb.speakers_heard(1) == 5 and ajb.speakers_heard(0) == 2 and ajb.speakers_heard(2) == 0 and ajb.speakers_heard(3) == 0
		and ajb._player.volume_db > -30.0,
		"zones: on the lawn, yard and patio speakers are heard, games room and lounge aren't (%d %d %d %d, %.1f dB)" % [ajb.speakers_heard(0),
		ajb.speakers_heard(1), ajb.speakers_heard(2), ajb.speakers_heard(3), ajb._player.volume_db])
	# By the east yard speaker the music comes from the east.
	a.place_at(Vector3(10.6, 0, 30.2), 0.0)
	await _wait(0.4)
	var toward: Vector3 = ajb._player.global_position - (ajb.ear() as Vector3)
	check(toward.x > 1.0, "zones: by the east yard speaker the music comes from the east (%s)" % toward)
	# Turning a zone down from one of its speakers turns it down for Bob too.
	ajb.step_zone(1, -3)
	await _wait(0.4)
	check(bjb.zone_level[1] == 3 and bjb.zone_db(1) < bjb.zone_db(0),
		"zones: Alice turns the yard down to 3, and Bob's yard is quieter (%.1f dB)" % bjb.zone_db(1))
	# In the games room the ceiling speakers are heard; muting the zone silences them, for both.
	a.place_at(Vector3(0, 0, -15.0), 0.0)
	await _wait(0.4)
	check(ajb.speakers_heard(2) == 4, "zones: in the games room its 4 ceiling speakers are heard")
	# Muffling: clear among the games room's speakers, muffled through the walls from the hall.
	var clear: float = ajb.muffle_hz()
	a.place_at(Vector3(0, 0, 0.0), 0.0)
	await _wait(1.5)
	var hall: float = ajb.muffle_hz()
	a.place_at(Vector3(0, 0, -15.0), 0.0)
	await _wait(1.5)
	check(clear > 8000.0 and hall < 1500.0 and ajb.muffle_hz() > 8000.0,
		"zones: the music is clear in the games room (%d Hz), muffled from the hall (%d Hz), clear again back in (%d Hz)" % [clear, hall, ajb.muffle_hz()])
	ajb.toggle_zone_mute(2)
	await _wait(0.4)
	check(bjb.zone_muted[2] and ajb.speakers_heard(2) == 0 and bjb.zone_db(2) <= -80.0, "zones: muting the games room silences it for both")
	# The secret room has 4 ceiling speakers of the lounge's.
	a.place_at(Vector3(-17.5, 0, -12.0), 0.0)
	await _wait(0.4)
	check(ajb.speakers_heard(3) >= 4, "zones: in the secret room its ceiling speakers are heard (%d lounge)" % ajb.speakers_heard(3))
	# They're the lounge's: its volume and mute work them.
	ajb.toggle_zone_mute(3)
	await _wait(0.3)
	check(ajb.speakers_heard(3) == 0, "zones: muting the lounge silences the secret room too")
	ajb.toggle_zone_mute(3)
	await _wait(0.3)
	# The menu's Music page: a song and the Lounge's mute, pressed like buttons.
	a.menu.open_at(a.camera.global_transform)
	a.menu.show_page("Music")
	var pressed: bool = (a.menu._song_buttons[5] as Node).press()
	await _wait(0.4)
	check(pressed and bjb.song == 5 and bjb.playing, "music page: picking song 6 plays it for Bob")
	var lounge_mute: Node = null
	for zc: Node in a.menu._pages["Music"].get_children():
		if zc.get("zone") == 3:
			lounge_mute = zc._mute
	check(lounge_mute != null and lounge_mute.press(), "music page: the Lounge row has a Mute button")
	await _wait(0.4)
	check(bjb.zone_muted[3] and bjb.zone_db(3) <= -80.0, "music page: muting the lounge mutes Bob's jukebox")
	lounge_mute.press()
	a.menu.close()
	await _wait(0.4)
	check(not bjb.zone_muted[3], "music page: and unmuting it")
	# A joiner gets the zones in the full state.
	bjb.set_zone(1, 9, true)
	bjb.handle(ajb.full_state(), a.my_slot)
	check(bjb.zone_level[1] == 3 and not bjb.zone_muted[1] and bjb.zone_muted[2], "zones: the full state carries every zone")
	# The mantel speakers' controls pop up when you walk up to the fireplace.
	var popup: Node3D = null
	for zc: Node in ajb.zone_controls:
		if zc.near > 0.0:
			popup = zc
	a.place_at(Vector3(-19.2, 0, 0.0), PI / 2)
	await _wait(0.2)
	var shown := popup != null and popup.visible
	a.place_at(Vector3(0, 0, 4.0), 0.0)
	await _wait(0.2)
	check(shown and not popup.visible, "zones: the mantel's controls show at the fireplace and hide away from it")
	ajb.toggle_zone_mute(2)
	ajb.step_zone(1, 3)
	await _wait(0.3)
	await _test_own_music(a, b)

	# Gym: scoreboard and gravity are shared.
	a.modules["gy"]._on_points(0, 3)
	a.modules["gy"]._on_planet(2)
	await _wait(0.5)
	check(b.modules["gy"].home == 3, "gym: Bob's scoreboard shows HOME 3")
	check(b.modules["gy"].planet == 2 and is_equal_approx(b.modules["bb"].balls[0].gravity_scale, 1.62 / 9.81), "gym: Moon gravity on Bob's balls")

	# Sky: the patio panel picks the sky (and its sun) for everyone.
	var asky: Node = a.modules["sky"]
	var bsky: Node = b.modules["sky"]
	check(asky.current == 0 and b.env.sky.sky_material is ProceduralSkyMaterial, "sky: both start with the sunset sky")
	asky._buttons[4].press()   # Savanna: a panorama, loaded on a thread
	for i in 40:
		if not asky.loading() and not bsky.loading() and bsky.current == 4:
			break
		await _wait(0.1)
	var pano := func(m: Main, file: String) -> bool:
		var sm: Material = m.env.sky.sky_material
		return sm is PanoramaSkyMaterial and (sm as PanoramaSkyMaterial).panorama != null \
			and (sm as PanoramaSkyMaterial).panorama.resource_path.ends_with(file)
	check(pano.call(a, "savanna.jpg") and pano.call(b, "savanna.jpg"), "sky: Savanna loads and shows for Alice and Bob")
	check(b.sun.global_basis.z.y > 0.7 and is_equal_approx(b.sun.light_energy, 1.3), "sky: Bob's sun is high, where Savanna's painted sun is")
	asky.pick(1)
	asky.pick(3)   # picked again before the first one loaded: the last pick wins
	for i in 40:
		if not asky.loading() and not bsky.loading() and bsky.current == 3:
			break
		await _wait(0.1)
	check(pano.call(a, "forest_clearing.jpg") and pano.call(b, "forest_clearing.jpg"), "sky: quick picks end on the last one, for both")
	asky.pick(7)   # Starry night: drawn in code, at once
	await _wait(0.5)
	check(b.env.sky.sky_material is ShaderMaterial and bsky.current == 7 and b.sun.light_energy < 0.5, "sky: starry night (and its dim moonlight) for Bob")
	bsky.set_sky(2, true)
	bsky.handle(asky.full_state(), a.my_slot)
	check(bsky.current == 7 and b.env.sky.sky_material is ShaderMaterial, "sky: the full state carries the sky")
	# The second panel, in the upstairs hallway's end wall, picks for everyone too, and both
	# panels show the same choice.
	var n_sky: int = asky.SKIES.size()
	var up_b: Node3D = asky._buttons[n_sky + 2]   # Cloudy day
	up_b.press()
	for k in 100:
		if not asky.loading() and not bsky.loading() and bsky.current == 2:
			break
		await _wait(0.1)
	var sels: Array = []
	for pn: Dictionary in bsky._panels:
		sels.append((pn["select"] as Node3D).position.is_equal_approx(bsky._cell_pos(2, bsky.Z_SELECT)))
	check(asky._panels.size() == 2 and up_b.global_position.y > Upstairs.TOP + 1.0 and up_b.global_position.x > 1.4
		and pano.call(b, "cloudy_day.jpg") and sels == [true, true],
		"sky: the panel in the upstairs hallway's wall picks Cloudy day for Bob, and both his panels mark it")
	asky.pick(0)
	await _wait(0.5)
	check(bsky.current == 0 and b.env.sky.sky_material is ProceduralSkyMaterial, "sky: back to sunset")

	# Chairs: a moved chair moves for Bob.
	var ch: Node = a.modules["fu"].chairs[0]
	ch.position = Vector3(-12.0, 0, -2.5)
	a.modules["fu"]._send(ch, false)
	await _wait(0.8)
	check(b.modules["fu"].chairs[0].position.distance_to(Vector3(-12.0, 0, -2.5)) < 0.05, "chairs: Bob sees the chair moved")

	# Arcade: scores and games are shared.
	var ask: Node = a.modules["sk"]
	ask._on_start(1)
	await _wait(0.4)
	ask._landed(1, ask.lanes[1]["balls"][0], 50)
	await _wait(0.5)
	check(b.modules["sk"].lanes[1]["score"] == 50 and b.modules["sk"].lanes[1]["rolls"] == 1, "skee-ball: Bob sees 50 on lane 2")
	a.modules["hs"]._on_start()
	await _wait(0.3)
	a.modules["hs"]._basket()
	await _wait(0.5)
	check(b.modules["hs"].score == 2 and b.modules["hs"].running, "hoops: Bob sees the basket")
	var asg: Node = a.modules["sg"]
	asg._on_start()
	var ti := -1
	for i in asg.targets.size():
		if asg.targets[i]["node"].visible and asg.targets[i]["rail"] == 1:
			ti = i
			break
	var tpos: Vector3 = asg.targets[ti]["node"].global_position + Vector3(0, 0.05, 0)
	var blaster: Node3D = asg.blasters[0]
	blaster.freeze = true
	blaster.global_transform = Transform3D(Basis.looking_at(Vector3(0, 0, -1)), tpos + Vector3(0, -0.05, 2.45))
	asg._fire(blaster, null)
	await _wait(0.5)
	check(asg.scores[0] == 25 and b.modules["sg"].scores[0] == 25, "gallery: a rabbit hit scores 25 for red on both")
	check(b.modules["sg"].targets[ti]["down"] > 0.0, "gallery: the rabbit flips down for Bob")
	var apb: Node = a.modules["pb"]
	apb._on_start()
	await _wait(0.6)
	check(b.modules["pb"].player_slot == a.me() and a.controls_captured == apb, "pinball: Bob sees Alice playing; her walking pauses")
	check(b.modules["pb"]._remote_ball.distance_to(apb._ball) < 0.01, "pinball: ball position streams to Bob")
	apb._on_quit()
	await _wait(0.4)
	check(b.modules["pb"].player_slot == -1 and a.controls_captured == null, "pinball: quitting frees the machine and walking")
	var amz: Node = a.modules["mz"]
	amz._on_start()
	await _wait(2.5)
	check(b.modules["mz"].player_slot == a.me() and b.modules["mz"].me_pos.distance_to(amz.me_pos) < 0.6, "maze: Bob's screen follows Alice's game")
	check(b.modules["mz"].seeds.size() == amz.seeds.size(), "maze: eaten seeds match (%d / %d)" % [b.modules["mz"].seeds.size(), amz.seeds.size()])
	amz._on_quit()
	var arc: Node = a.modules["rc"]
	arc._on_start()
	await _wait(0.5)
	check(b.modules["rc"].running and b.modules["rc"].player_name == arc.player_name, "racer: Bob sees Alice driving")
	arc._on_quit()
	await _wait(0.4)
	check(not b.modules["rc"].running and a.controls_captured == null, "racer: quit frees the cabinet")

	# Bartender: Alice walks up to the bar and gets served; Bob sees the drink on the counter.
	a.place_at(Vector3(-11.0, 0, -16.4), PI / 2)
	await _wait(6.0)
	var served := false
	for d: Node3D in b.modules["bt"].drinks:
		if d.visible and d.global_position.distance_to(Vector3(-12.2, 1.11, -16.4)) < 0.3:
			served = true
	check(served, "bartender: Alice got a drink, and Bob sees it on the bar")
	a.place_at(Vector3(0, 0, 4.0), 0.0)

	# Props: index lookups by kind.
	var apr: Node = a.modules["pr"]
	var bpr: Node = b.modules["pr"]
	var first := func(kind: String) -> int:
		for p: Node in apr.props:
			if p.kind == kind:
				return p.index
		return -1
	var fire_pit := Vector3(-5.0, 0.3, 15.0)
	var pit_fire: Node = null
	for h: Node in a.get_tree().get_nodes_in_group("heat"):
		if h.has_method("stoke") and a.is_ancestor_of(h) and (h as Node3D).global_position.distance_to(fire_pit) < 0.5:
			pit_fire = h
	check(pit_fire != null, "props: found the fire pit")
	# Log onto the fire pit: it stays, catches (for both), feeds the fire, and the rack restocks.
	var li: int = first.call("log")
	var lg: Node = apr.props[li]
	var rack_at: Vector3 = apr._slot_home[lg.slot]
	ah.global_position = lg.global_position
	a.try_grab(ah)
	check(ah.held == lg, "props: Alice grabbed a log")
	ah.global_position = fire_pit + Vector3(0.1, 0.45, 0.25)
	await _wait(0.3)
	ah.velocity = Vector3.ZERO
	a.release(ah)
	await _wait(1.5)
	check(lg.visible and bpr.props[li].visible and pit_fire.contains(lg.global_position), "props: the log stays on the fire")
	check(pit_fire.intensity > 1.1, "props: the fire flared as it went on (intensity %.2f)" % pit_fire.intensity)
	await _wait(5.0)
	check(lg.burn > 0.9 and bpr.props[li].burn > 0.9, "props: it caught, for both (%.2f / %.2f)" % [lg.burn, bpr.props[li].burn])
	check(pit_fire.fuel > 0.5 and b.modules["pr"]._fuel.size() > 0, "props: it feeds the fire (fuel %.2f)" % pit_fire.fuel)
	var restocked := [false, false]
	for k in 2:
		for p: Node in [apr, bpr][k].props:
			if p.kind == "log" and p.visible and p.global_position.distance_to(rack_at) < 0.3:
				restocked[k] = true
	check(restocked[0] and restocked[1], "props: the rack got another log from the pool")
	# Taken out and put down on the patio, it goes out.
	ah.global_position = lg.global_position
	a.try_grab(ah)
	ah.global_position = fire_pit + Vector3(0, 0.2, -1.4)
	await _wait(0.3)
	ah.velocity = Vector3.ZERO
	a.release(ah)
	await _wait(3.6)
	check(lg.burn == 0.0 and bpr.props[li].burn == 0.0 and lg.visible, "props: out of the pit it goes out (%.2f / %.2f)" % [lg.burn, bpr.props[li].burn])
	check(pit_fire.fuel < 0.01, "props: and the fire has nothing to burn again")
	# Back on, and ten minutes on: charred black, then ash, gone for both and back in the pool.
	ah.global_position = lg.global_position
	a.try_grab(ah)
	ah.global_position = fire_pit + Vector3(-0.1, 0.45, 0.1)
	await _wait(0.3)
	ah.velocity = Vector3.ZERO
	a.release(ah)
	await _wait(2.5)
	lg.cook = apr.BURN_S + apr.ASH_S - 1.0
	bpr.props[li].cook = lg.cook
	await _wait(0.2)
	check(lg.shown_burn.y >= 1.0 and bpr.props[li].shown_burn.y >= 1.0 and lg.shown_burn.z > 0.9, "props: a long-burnt log is charred black and ashen")
	await _wait(2.0)
	check(not lg.visible and not bpr.props[li].visible and lg.gone_until > 1.0e6, "props: burnt away for both, back to the pool")
	# Meat on the grill cooks, and Bob sees it cooking too.
	var mi: int = first.call("patty")
	var grill_top: Vector3 = apr._grill.global_position
	ah.global_position = apr.props[mi].global_position
	a.try_grab(ah)
	ah.global_position = grill_top + Vector3(0.15, 0.08, 0.0)
	await _wait(0.3)
	a.release(ah)
	await _wait(3.0)
	check(apr.props[mi].cook > 0.05 and bpr.props[mi].cook > 0.05, "props: patty cooking (%.2f / %.2f)" % [apr.props[mi].cook, bpr.props[mi].cook])
	# Marshmallow: held in the flames it toasts and catches fire; shaking puts it out; eating resets it.
	var si: int = first.call("marsh")
	ah.global_position = apr.props[si].to_global(Vector3(0, 0, 0.37))
	a.try_grab(ah)
	check(ah.held == apr.props[si], "props: Alice picked up a marshmallow stick")
	await _wait(0.1)
	var tip_offset: Vector3 = apr.props[si].tip() - ah.global_position
	ah.global_position = fire_pit + Vector3(0, 0.35, 0) - tip_offset
	await _wait(4.0)
	check(apr.props[si].cook > 0.3, "props: marshmallow toasting (%.2f)" % apr.props[si].cook)
	check(apr.props[si].on_fire and bpr.props[si].on_fire, "props: left in the flames it caught fire (both see it)")
	ah.global_position += Vector3(0, 0, -1.5)
	ah.velocity = Vector3(4, 0, 0)
	await _wait(0.2)
	ah.velocity = Vector3.ZERO
	check(not apr.props[si].on_fire and not bpr.props[si].on_fire, "props: shaking puts it out")
	var mouth: Vector3 = apr._mouth()
	ah.global_position = mouth - (apr.props[si].tip() - ah.global_position)
	await _wait(0.3)
	check(apr.props[si].cook < 0.05 and bpr.props[si].cook < 0.05, "props: eaten (fresh one on the stick)")
	a.release(ah)
	# Cake thrown hard splats and comes back.
	var ci: int = first.call("cake")
	ah.global_position = apr.props[ci].global_position + Vector3(0, 0.05, 0)
	a.try_grab(ah)
	ah.global_position = Vector3(0, 2.0, -0.5)
	await _wait(0.3)
	ah.velocity = Vector3(0, -2, -7)
	a.release(ah)
	ah.velocity = Vector3.ZERO
	var splat_from := Time.get_ticks_msec()
	await _wait(1.0)
	check(not apr.props[ci].visible and not bpr.props[ci].visible, "props: cake splatted for both")
	# Its crumbs reuse the materials made at the start: new ones compiled shaders mid-game on the
	# Quest, and the game hung for a moment as it splatted.
	var bursts: Array = []
	for pr: Node in [apr, bpr]:
		bursts.append_array(pr.get_children().filter(func(n: Node) -> bool: return n is GPUParticles3D and n.amount == 40))
	check(bursts.size() == 2 and bursts.all(func(p: GPUParticles3D) -> bool:
		return p.process_material == apr._crumb_pm or p.process_material == bpr._crumb_pm),
		"props: the splat's crumbs reuse the startup materials (%d bursts, %d ms)" % [bursts.size(), Time.get_ticks_msec() - splat_from])
	await _wait(3.0)
	check(apr.props[ci].visible and apr.props[ci].global_position.distance_to(apr.props[ci].home.origin) < 0.1, "props: fresh cake back on the table")
	# Cornhole: a bag dropped into the hole scores.
	var gi: int = first.call("bag")
	ah.global_position = apr.props[gi].global_position
	a.try_grab(ah)
	var hole: Vector3 = apr._boards[0].to_global(Vector3(0, 0, -0.37))
	ah.global_position = hole + Vector3(0, 0.25, 0)
	await _wait(0.3)
	a.release(ah)
	await _wait(1.5)
	check(apr.props[gi].scored, "props: bag through the hole scored")
	check(bpr.props[gi].global_position.distance_to(apr.props[gi].global_position) < 0.2, "props: Bob sees the bag where it landed")
	# A beer on the hot tub's lip: it stays put there, Alice can pick it up, and Bob sees her lift it.
	var ei: int = first.call("beer")
	var beer: Node3D = apr.props[ei]
	var settled: float = beer.global_position.distance_to(beer.home.origin)
	ah.global_position = beer.global_position + Vector3(0, 0.08, 0)
	a.try_grab(ah)
	var grabbed: bool = ah.held == beer
	ah.global_position += Vector3(0, 0.4, 0)
	await _wait(0.5)
	var lifted: float = bpr.props[ei].global_position.y - beer.home.origin.y
	a.release(ah)
	check(settled < 0.02 and grabbed and lifted > 0.3,
		"props: a beer resting on the hot tub's lip (%.3f off), Alice picks it up, Bob sees it lifted (%.2f)" % [settled, lifted])

	# Hot tub: jets and lights are shared, and so are the seats.
	var aht: Node = a.modules["ht"]
	var bht: Node = b.modules["ht"]
	aht._on_lights()
	aht._on_jets()
	await _wait(0.4)
	check(bht.light_mode == 2 and not bht.jets, "hot tub: Bob sees Alice switch the lights to violet and the jets off")
	# The guests start away (hidden, not posed) until someone presses GUESTS behind the bar.
	var away := func(ht: Node) -> bool:
		for g: Node3D in [ht.guest, ht.guest2, ht.guest3]:
			if g.visible or g.process_mode != Node.PROCESS_MODE_DISABLED:
				return false
		return not ht.guests_on
	check(away.call(aht) and away.call(bht), "hot tub: the guests are away when the game starts")
	# Cardboard boxes are piled in front of the GUESTS button: no laser can reach it until
	# they're moved, for Alice and for Bob.
	var boxes: Array = apr.props_of("box")
	check(boxes.size() == 4 and aht._guests_b.collision_layer == 0 and bht._guests_b.collision_layer == 0,
		"tiki bar: %d boxes hide the GUESTS button from the lasers" % boxes.size())
	for k in boxes.size():
		var away_xf := Transform3D(Basis.IDENTITY, aht.global_transform * Vector3(1.0 + 0.42 * k, aht.DECK_Y + 0.4, -3.05))
		apr.place(boxes[k], away_xf)
	await _wait(1.0)
	check(aht._guests_b.collision_layer == Kit.LAYER_UI and bht._guests_b.collision_layer == Kit.LAYER_UI,
		"tiki bar: moved aside, the boxes uncover the button for both")
	# Two kegs: one on the deck by the boxes, one in the pit. Dropped into the pit, a keg lands
	# on its floor (props collide with the pit, players walk it with floor_drop).
	var kegs: Array = apr.props_of("keg")
	var bkegs: Array = b.modules["pr"].props_of("keg")
	if kegs.size() == 2:
		var kh: Transform3D = aht.keg_homes()[1]
		apr.place(kegs[1], Transform3D(kh.basis, kh.origin + Vector3(0, 0.35, 0)))
		await _wait(1.5)
	var keg_y := func(k: Node3D) -> float: return aht.to_local(k.global_position).y
	check(kegs.size() == 2 and bkegs.size() == 2 and absf(keg_y.call(kegs[0]) - aht.DECK_Y) < 0.03
		and absf(keg_y.call(kegs[1]) - aht.FLOOR_Y) < 0.03 and absf(keg_y.call(bkegs[1]) - aht.FLOOR_Y) < 0.03,
		"tiki bar: a keg on the deck, and one dropped in the pit lands on its floor for both (%.2f, %.2f)"
		% [keg_y.call(kegs[1]) if kegs.size() == 2 else 0.0, keg_y.call(bkegs[1]) if bkegs.size() == 2 else 0.0])
	# A keg is grabbed anywhere on it, like a box: at its rim up top as well as at its middle,
	# but not from 30 cm away (the hands take anything under 0.16).
	if kegs.size() == 2:
		var kg: Node3D = kegs[0]
		var rim: float = kg.grab_distance(kg.to_global(Vector3(0.19, 0.6, 0.0)))
		var side: float = kg.grab_distance(kg.to_global(Vector3(0.0, 0.3, 0.25)))
		var far: float = kg.grab_distance(kg.to_global(Vector3(0.0, 0.3, 0.55)))
		check(rim < 0.0 and side < 0.16 and far > 0.16, "tiki bar: a keg is grabbed anywhere on it (rim %.2f, side %.2f, 30 cm off %.2f)" % [rim, side, far])
	check(aht._guests_b.press(), "hot tub: Alice presses GUESTS behind the bar")
	await _wait(0.4)
	var out := func(ht: Node) -> bool:
		for g: Node3D in [ht.guest, ht.guest2, ht.guest3]:
			if not g.visible or g.process_mode != Node.PROCESS_MODE_INHERIT:
				return false
		return ht.guests_on
	check(out.call(aht) and out.call(bht), "hot tub: the guests come out for Alice and Bob")
	# The menu's Travel > Hot Tub puts Alice on the deck at the foot of the steps, facing in.
	a.travel("Hot Tub")
	await _wait(0.3)
	var spot: Vector3 = aht.travel_spot()[0]
	var cam_at: Vector3 = a.camera.global_position
	check(Vector2(cam_at.x - spot.x, cam_at.z - spot.z).length() < 0.1 and not aht.head_over_water(cam_at),
		"travel: Hot Tub puts Alice by the steps (%.2f m off), outside the water" % Vector2(cam_at.x - spot.x, cam_at.z - spot.z).length())
	# Alice walks into the tub: her floor drops to the tub's, so the water (0.92 m deep) is at
	# her waist standing. Bob sees her low in the water.
	var tub_mid: Vector3 = aht.global_position
	var water_y: float = aht.global_position.y + aht.WATER_Y
	a.place_at(Vector3(tub_mid.x, 0, tub_mid.z), 0.0)
	await _wait(0.8)
	var a_eye := a.camera.global_position.y
	check(absf(a.origin.position.y - (aht.FLOOR_Y - aht.GROUND)) < 0.01 and absf(a_eye - 1.6 - (aht.FLOOR_Y - aht.GROUND)) < 0.01,
		"hot tub: walking in drops Alice to the tub floor (eyes %.2f m above the water)" % (a_eye - water_y))
	var a_av: Node = b.avatars.get(a.my_slot)
	check(a_av != null and absf(a_av.head_position().y - a_eye) < 0.05, "hot tub: Bob sees Alice's head low in the water")
	# The steps from the lawn down into the bar's pit: a step down at a time, then the pit floor.
	var floor_at := func(lx: float, lz: float) -> float:
		var p: Vector3 = aht.global_transform * Vector3(lx, 0, lz)
		return aht.floor_drop(Vector3(p.x, 1.6, p.z))
	check(absf(floor_at.call(-1.94, -2.0) - (-0.31)) < 0.005 and absf(floor_at.call(0.0, -1.95) - (aht.FLOOR_Y - aht.GROUND)) < 0.005
		and absf(floor_at.call(-2.8, -2.0)) < 0.005,
		"tiki bar: the steps go down a step at a time from the lawn to the pit's floor (%.2f, %.2f)" % [floor_at.call(-1.94, -2.0), floor_at.call(0.0, -1.95)])
	# The costly refracting water is only drawn for someone on the tub's deck.
	var bcam: Vector3 = b.camera.global_position
	check(aht._water.material_override == aht._water_mats[1] and b.modules["ht"]._water.material_override == b.modules["ht"]._water_mats[0]
		and aht.head_on_deck(aht.global_transform * Vector3(-2.3, 1.6, 0.0)) and not aht.head_on_deck(aht.global_transform * Vector3(-2.8, 1.6, 0.0))
		and not aht.head_on_deck(bcam),
		"hot tub: Alice (in it) sees refracting water, Bob (off the deck) the cheaper see-through kind; it changes at the deck's edge")
	# Swim-up bar: Alice wades up to the counter and the second bartender serves her there.
	var at_bar: Vector3 = aht.global_transform * Vector3(0.2, 0, aht.Z_BACK + 0.35)
	a.place_at(Vector3(at_bar.x, 0, at_bar.z), aht.rotation.y)
	var bt2: Node = b.modules["bt2"]
	# A fill light under the counter lights the bartender's face, and only her (it would shine
	# through the counter onto the tub otherwise: no shadows).
	var fills: Array = aht.find_children("*", "OmniLight3D", true, false).filter(func(o: OmniLight3D) -> bool: return o.light_cull_mask == Kit.VIS_BAR_FILL)
	var her: Array = a.modules["bt2"].find_children("*", "MeshInstance3D", true, false).filter(func(her_mi: MeshInstance3D) -> bool: return her_mi.layers & Kit.VIS_BAR_FILL)
	var others := 0
	for tub_gi: Node in aht.find_children("*", "GeometryInstance3D", true, false):
		if (tub_gi as GeometryInstance3D).layers & Kit.VIS_BAR_FILL:
			others += 1
	check(fills.size() == 1 and her.size() > 0 and others == 0,
		"swim-up bar: a fill light under the counter lights only the bartender (%d of her meshes)" % her.size())
	var bar_spot: Vector3 = bt2._frame * Vector3(0.2, 1.112, 0.66)
	var served_at_bar := func() -> bool:
		for d: Node3D in bt2.drinks:
			if d.visible and d.global_position.distance_to(bar_spot) < 0.35:
				return true
		return false
	await _wait(6.0)
	check(not served_at_bar.call(), "swim-up bar: no drink until Alice orders one")
	check(a.modules["bt2"]._order_b.press(), "swim-up bar: Alice presses ORDER A DRINK")
	await _wait(6.0)
	check(served_at_bar.call(), "swim-up bar: Alice got the drink she ordered, and Bob sees it")
	# The guests on the benches (local, not networked) look around casually, but someone who
	# has just come near gets a look first: forget who they've seen and they look again.
	var g1: Node3D = aht.guest
	var g2: Node3D = aht.guest2
	g1._gaze._seen.clear()
	g2._gaze._seen.clear()
	aht.guest3._gaze._seen.clear()
	# Now and then the bench guests fidget: a kick swings a foot forward, a lifted forearm
	# raises the hand off the lip. Then they're held still for the resting-pose checks.
	for g: Node3D in [g1, g2]:
		g.fidgets = false
		g._fid_kind = ""
	await _wait(0.1)
	var fwd_g2: Vector3 = -g2.global_basis.z
	var foot0: Vector3 = g2._wpos("R_Foot")
	var hand0: Vector3 = g1._wpos("L_Hand")
	g2.start_fidget("kick", 1.0)
	g1.start_fidget("lip", -1.0)
	await _wait(0.9)
	var kicked: float = (g2._wpos("R_Foot") - foot0).dot(fwd_g2)
	var lifted_hand: float = g1._wpos("L_Hand").y - hand0.y
	check(kicked > 0.08 and lifted_hand > 0.05,
		"hot tub guests fidget: a kick swings a foot %.2f m forward, a forearm lifts a hand %.2f m" % [kicked, lifted_hand])
	# The guest on the lip fidgets too: a kick lifts a foot up out of the water, a hand goes up
	# to her hair, and she stretches both arms up over her head. The bather's hand on her thigh
	# goes up to her hair now and then as well.
	var sit: Node3D = aht.guest3
	sit.fidgets = false
	sit._fid_kind = ""
	g2._fid_kind = ""
	await _wait(0.1)
	var sfoot0: Vector3 = sit._wpos("L_Foot")
	# (Each held at its fullest once it gets there, and measured once the slowest it can ease in,
	# with its random stretch, has passed.)
	sit.hold_fidget("splash", -1.0)
	g1.hold_fidget("hair", 1.0)
	g2.hold_fidget("lip", -1.0)   # and the realistic guest's hand comes up as she lifts it
	await _wait(maxf(_fid_in(sit, "splash"), maxf(_fid_in(g1, "hair"), _fid_in(g2, "lip"))))
	var splashed: float = sit._wpos("L_Foot").y - sfoot0.y
	var bather_hair: float = g1._wpos("R_Hand").distance_to(g1._wpos("Head"))
	var wave_up: float = g2._wpos("L_Mid1").y - g2._wpos("L_Hand").y
	sit.hold_fidget("hair", 1.0)
	await _wait(_fid_in(sit, "hair"))
	var sit_hair: float = sit._wpos("R_Hand").distance_to(sit._wpos("Head"))
	sit.hold_fidget("stretch", 1.0)
	await _wait(_fid_in(sit, "stretch"))
	var over: float = minf(sit._wpos("L_Hand").y, sit._wpos("R_Hand").y) - sit._wpos("Head").y
	check(splashed > 0.015 and sit_hair < 0.2 and over > 0.1 and bather_hair < 0.25 and wave_up > 0.02,
		"hot tub guests fidget more: a kick lifts a foot %.2f m, a hand to her hair (%.2f m from her head; the bather's %.2f m), a stretch puts both hands %.2f m over her head, a lifted hand comes up %.2f m as if to wave" % [splashed, sit_hair, bather_hair, over, wave_up])
	for g: Node3D in [g1, g2, sit]:
		g.fidgets = false
		g._fid_kind = ""
		g._fid_hold = false
		g._gaze._seen.clear()   # a fresh first look at whoever's near
	await _wait(1.5)
	# The bather (hot_tub_bather.gd): one of the model's 15 copies kept, the bikini painted on,
	# and she looks at someone who comes near.
	var hb1: int = g1._b["Head"]
	var hp1: Transform3D = g1._sk.get_bone_global_pose(hb1)
	var fwd1: Vector3 = g1._sk.global_basis * ((hp1.basis * g1._sk.get_bone_global_rest(hb1).basis.inverse()) * (g1._to_sk * Vector3.FORWARD))
	var who1: Variant = g1._gaze._person
	var look1: Vector3 = g1._gaze.near.get(who1, Vector3.INF) if who1 != null else Vector3.INF
	var facing1 := fwd1.normalized().dot((look1 - g1._sk.global_transform * hp1.origin).normalized()) if look1 != Vector3.INF else -1.0
	var suits := 0
	for part: MeshInstance3D in g1.find_children("*", "MeshInstance3D", true, false):
		if part.get_active_material(0) is ShaderMaterial:
			suits += 1
	var copies := g1.find_children("*", "Skeleton3D", true, false).size()
	check(copies == 1 and suits == 1 and facing1 > 0.95,
		"hot tub bather: one copy, bikini on, and looks at someone who comes near (%d copies, cos %.2f)" % [copies, facing1])
	# The realistic guest (hot_tub_guest.gd) too; she's in swimwear (no shirt or shorts), her
	# elbows rest on the lip (not in it) and her toes are clear of the tub floor.
	var hb: int = g2._b["Head"]
	var hp: Transform3D = g2._sk.get_bone_global_pose(hb)
	var fwd: Vector3 = g2._sk.global_basis * ((hp.basis * g2._sk.get_bone_global_rest(hb).basis.inverse()) * (g2._to_sk * Vector3.FORWARD))
	var who2: Variant = g2._gaze._person
	var look2: Vector3 = g2._gaze.near.get(who2, Vector3.INF) if who2 != null else Vector3.INF
	var facing2 := fwd.normalized().dot((look2 - g2._sk.global_transform * hp.origin).normalized()) if look2 != Vector3.INF else -1.0
	var clothes := false
	for part: MeshInstance3D in g2.find_children("*", "MeshInstance3D", true, false):
		var pm := part.get_active_material(0)
		clothes = clothes or (pm != null and pm.resource_name in ["Denim_shorts", "Female_T_Shirt"])
	check(facing2 > 0.95 and not clothes,
		"hot tub realistic guest: in swimwear, and looks at someone who comes near (cos %.2f)" % facing2)
	var lip_y: float = (aht.global_transform * Vector3(0, aht.LIP_TOP, 0)).y
	var floor_y: float = aht.floor_height()
	var ok := true
	for side: String in ["L_", "R_"]:
		var elbow: Vector3 = g2._wpos(side + "Forearm")
		ok = ok and elbow.y > lip_y + 0.02 and elbow.y < lip_y + 0.06
		for toe: String in ["BigToe1", "ToeBase", "Foot"]:
			ok = ok and g2._wpos(side + toe).y > floor_y + 0.02
	check(ok, "hot tub realistic guest: elbows resting on the lip, toes clear of the floor")
	var el1: Vector3 = g1._wpos("L_Forearm")
	var hand_gap: float = g1._wpos("R_Hand").distance_to(g1._thigh_spot(1.0))
	var ok1 := el1.y > lip_y + 0.02 and el1.y < lip_y + 0.06 and hand_gap < 0.01
	for side: String in ["L_", "R_"]:
		for toe: String in ["BigToe1", "ToeBase", "Foot"]:
			ok1 = ok1 and g1._wpos(side + toe).y > floor_y + 0.02
	check(ok1, "hot tub bather: left elbow on the lip (%.3f), right hand on her thigh (%.3f off), toes clear of the floor" % [el1.y - lip_y, hand_gap])
	# Her seat is raised (HotTub.SEAT_RAISE) so her shoulder sits above the elbow on the lip, not
	# hunched up to it; her hand lies on her thigh without sinking into it.
	var into: float = _into_thigh(g1, "R_")
	var shoulder_up: float = g1._wpos("L_Upperarm").y - el1.y
	# Her upper arm goes out to her side, not pulled back behind her.
	var ua: Vector3 = (el1 - g1._wpos("L_Upperarm")).normalized()
	var ua_back: float = ua.dot(g1.global_basis.z)
	# Her hand on the lip dangles over the water, clear of the lip and the tub's inside wall.
	var in_wall := 0
	var tinv: Transform3D = aht.global_transform.affine_inverse()
	for v: Vector3 in _verts(g1, "L_Hand"):
		var l := tinv * v
		if Vector2(l.x, l.z - aht.ZC).length() > aht.R - 0.003 and l.y < aht.LIP_TOP + 0.003:
			in_wall += 1
	# Her hand rests on her thigh: its fingertips may press up to 1 cm into it (the owner set
	# _thigh_top = 0.10 and keeps that pose), no more.
	check(into < 0.01 and shoulder_up > 0.0 and ua_back < 0.8 and in_wall == 0,
		"hot tub bather: shoulder above the elbow on the lip (%.3f), upper arm out to the side (%.2f back), dangling hand clear of the edge (%d vertices in it), hand on her thigh, at most 1 cm into it (%.3f)" % [shoulder_up, ua_back, in_wall, into])
	# Both her thumbs stand out on their own, clear of her fingers, along the forearm's line.
	var thumb_gap := INF
	var thumb_along := 1.0
	var bsk: Skeleton3D = g1._sk
	for lr: String in ["Left", "Right"]:
		var bside := "L_" if lr == "Left" else "R_"
		var t1: Vector3 = bsk.global_transform * bsk.get_bone_global_pose(g1._bone_named("mixamorig_%sHandThumb1" % lr)).origin
		var tip: Vector3 = bsk.global_transform * bsk.get_bone_global_pose(g1._bone_named("mixamorig_%sHandThumb4" % lr)).origin
		for fname: String in ["Index", "Middle"]:
			for k in [1, 2, 3, 4]:
				var fb: int = g1._bone_named("mixamorig_%sHand%s%d" % [lr, fname, k])
				if fb >= 0:
					thumb_gap = minf(thumb_gap, tip.distance_to(bsk.global_transform * bsk.get_bone_global_pose(fb).origin))
		var fore: Vector3 = (g1._wpos(bside + "Hand") - g1._wpos(bside + "Forearm")).normalized()
		thumb_along = minf(thumb_along, (tip - t1).normalized().dot(fore))
	check(thumb_gap > 0.03 and thumb_along > 0.8,
		"hot tub bather: thumbs out on their own (tips %.3f m from her fingers), along the forearm (%.2f)" % [thumb_gap, thumb_along])
	# The realistic guest's hands on the lip are clear of the swim-up bar's counter.
	var in_counter := 0
	var inv: Transform3D = aht.global_transform.affine_inverse()
	var counter_x: float = sqrt(aht.RF * aht.RF - pow(aht.Z_BACK - aht.ZC, 2.0)) + 0.1
	for side: String in ["L_", "R_"]:
		for v: Vector3 in _verts(g2, side + "Hand"):
			var l := inv * v
			if absf(l.x) < counter_x and l.z < aht.COUNTER_Z.y + 0.01 and l.y > aht.COUNTER_TOP - 0.07 and l.y < aht.COUNTER_TOP + 0.01:
				in_counter += 1
	check(in_counter == 0, "hot tub realistic guest: hands clear of the bar counter (%d vertices in it)" % in_counter)
	# Her hands hang off the lip's inner edge the way relaxed hands do: palm down toward the
	# water, the thumb on her body's side (her forearms point forward along the lip), clear of
	# the lip and the tub wall under it, the fingers curled a little toward the palm (the middle
	# finger's tip nearer the wrist than when straight).
	var in_lip := 0
	var curled := true
	var palm_down := 1.0
	var thumb_in := 1.0
	var chest: Vector3 = g2._wpos("Spine02")
	for side: String in ["L_", "R_"]:
		for v: Vector3 in _verts(g2, side + "Hand"):
			var l := inv * v
			var rad := Vector2(l.x, l.z - aht.ZC).length()
			if (rad > aht.R - 0.038 and l.y > aht.RIM_Y and l.y < aht.LIP_TOP - 0.002) or (rad > aht.R + 0.002 and l.y <= aht.RIM_Y):
				in_lip += 1
		var straight: float = g2._len(side + "Hand", side + "Mid1") + g2._len(side + "Mid1", side + "Mid2") + g2._len(side + "Mid2", side + "Mid3")
		curled = curled and g2._wpos(side + "Mid3").distance_to(g2._wpos(side + "Hand")) < straight - 0.004
		var wrist: Vector3 = g2._wpos(side + "Hand")
		palm_down = minf(palm_down, -g2._palm_normal(side, -1.0 if side == "L_" else 1.0).y)
		var thumb: Vector3 = g2._wpos(side + "Thumb3") - (wrist + g2._wpos(side + "Mid1")) / 2.0
		var to_body := Vector3(chest.x - wrist.x, 0.0, chest.z - wrist.z).normalized()
		thumb_in = minf(thumb_in, Vector3(thumb.x, 0.0, thumb.z).normalized().dot(to_body))
	var hang: float = g2._wpos("L_Hand").y - g2._wpos("L_Mid1").y
	check(in_lip == 0 and curled and hang > 0.04 and palm_down > 0.3 and thumb_in > 0.5,
		"hot tub realistic guest: hands hang off the lip's edge (knuckles %.3f m below the wrist), palms down (%.2f), thumbs to her body (%.2f), fingers curled, clear of the lip (%d vertices in it)" % [hang, palm_down, thumb_in, in_lip])
	# The guest on the lip (hot_tub_sitter.gd): no wrap skirt or sandals, sitting on the lip with
	# her hands on her thighs, feet in the water and clear of the bench and floor; and she looks at
	# someone who comes near.
	var g3: Node3D = aht.guest3
	var hb3: int = g3._b["Head"]
	var hp3: Transform3D = g3._sk.get_bone_global_pose(hb3)
	var fwd3: Vector3 = g3._sk.global_basis * ((hp3.basis * g3._sk.get_bone_global_rest(hb3).basis.inverse()) * (g3._to_sk * Vector3.FORWARD))
	var who3: Variant = g3._gaze._person
	var look3: Vector3 = g3._gaze.near.get(who3, Vector3.INF) if who3 != null else Vector3.INF
	var facing3 := fwd3.normalized().dot((look3 - g3._sk.global_transform * hp3.origin).normalized()) if look3 != Vector3.INF else -1.0
	var wrap := false
	for part: MeshInstance3D in g3.find_children("*", "MeshInstance3D", true, false):
		var pm := part.get_active_material(0)
		wrap = wrap or (pm != null and pm.resource_name in ["Cloth", "Lace", "Sandals"])
	check(facing3 > 0.95 and not wrap,
		"hot tub lip guest: in her bikini, and looks at someone who comes near (cos %.2f)" % facing3)
	var bench_y: float = (aht.global_transform * Vector3(0, aht.BENCH_Y, 0)).y
	var seat := ""
	for side: String in ["L_", "R_"]:
		var hip3: Vector3 = g3._wpos(side + "Thigh")
		if hip3.y < lip_y + 0.04 or hip3.y > lip_y + 0.13:
			seat += " %ship %.3f" % [side, hip3.y - lip_y]
		var hand_off: float = g3._wpos(side + "Hand").distance_to(g3._thigh_spot(-1.0 if side == "L_" else 1.0))
		if hand_off > 0.01:
			seat += " %shand off her thigh by %.3f" % [side, hand_off]
		if g3._wpos(side + "Foot").y > water_y - 0.05:
			seat += " %sfoot out of the water" % side
		for toe: String in ["BigToe1", "ToeBase", "Foot"]:
			if g3._wpos(side + toe).y < bench_y - 0.01:   # (her left shin swings back, so its toes come close)
				seat += " %s%s %.3f" % [side, toe, g3._wpos(side + toe).y - bench_y]
	check(seat == "", "hot tub lip guest: sitting on the lip, hands on her thighs, feet in the water%s" % seat)
	# Her face plays her model's clip (on the meshes round her eyes, her brows and lashes too),
	# blinks, and smiles at whoever she's looking at.
	var face_mi: MeshInstance3D = null
	var face_meshes := {}
	for e: Array in g2._face:
		face_meshes[e[0]] = true
		if (e[0] as MeshInstance3D).mesh.surface_get_material(0).resource_name.contains("Skin_Head"):
			face_mi = e[0]
	var blink_meshes := {}
	for e: Array in g2._blinks:
		blink_meshes[e[0]] = true
	var shapes0 := PackedFloat32Array()
	for k in face_mi.get_blend_shape_count():
		shapes0.append(face_mi.get_blend_shape_value(k))
	await _wait(0.6)
	var moved := 0.0
	for k in face_mi.get_blend_shape_count():
		moved += absf(face_mi.get_blend_shape_value(k) - shapes0[k])
	g2._blink_wait = 99.0
	g2._blink_t = 0.0
	await _wait(0.1)
	var shut: float = face_mi.get_blend_shape_value(g2.BLINK[0])
	g2._smile_w = 0.0
	g2._gaze._person = who2
	g2._gaze._hold = 5.0
	await _wait(1.2)
	var smile: float = face_mi.get_blend_shape_value(g2.SMILE[0])
	check(face_meshes.size() >= 6 and blink_meshes.size() >= 4 and moved > 0.05 and shut > 0.5 and smile > 0.2,
		"hot tub realistic guest: her face moves (%d meshes, %.2f in 0.6 s), blinks (%.2f shut, %d meshes) and smiles at someone (%.2f)" % [face_meshes.size(), moved, shut, blink_meshes.size(), smile])
	# Her upper lids never sit above the tops of her irises: looking at something close in front
	# of her (her eyes turn down in her head), each lid comes down to its iris, though the clip
	# alone would leave white showing over it.
	g2._blink_wait = 99.0
	g2._gaze._person = null
	g2._gaze._spot = g2._wpos("Head") + g2.global_basis.y * 0.07 - g2.global_basis.z * 0.5 + Vector3.UP * 0.1
	g2._gaze._hold = 99.0
	await _wait(1.5)
	var lids := ""
	var lowered := 0.0
	for k in 2:
		var gap: float = g2.lid_gap(k)
		var now := face_mi.get_blend_shape_value(g2.BLINK[k])
		var clip := 0.0
		for e: Array in g2._blinks:
			if e[0] == face_mi and e[3] == k:
				clip = g2._clip.blend_shape_track_interpolate(e[2], g2._face_t)
		face_mi.set_blend_shape_value(g2.BLINK[k], clip)
		var bare: float = g2.lid_gap(k)
		face_mi.set_blend_shape_value(g2.BLINK[k], now)
		lowered = maxf(lowered, now - clip)
		lids += " %.3f (%.3f without)" % [gap, bare]
		if gap > 0.0:
			lids += " ABOVE"
	g2._gaze._hold = 0.0
	check(not lids.contains("ABOVE") and lowered > 0.03,
		"hot tub realistic guest: her upper lids come down to her irises (lid over iris top, share of the eye:%s; lowered %.2f)" % [lids, lowered])
	var step: Vector3 = aht.global_transform * Vector3(0, 0, (aht.Z_FRONT + aht.WALL + aht.STEP_Z) / 2.0 + 0.05)
	a.place_at(Vector3(step.x, 0, step.z), 0.0)
	await _wait(0.3)
	check(absf(a.origin.position.y - (aht.STEP_TOP - aht.GROUND)) < 0.01, "hot tub: the step up to the sill lifts Alice")
	var deck: Vector3 = aht.global_transform * Vector3(0, 0, aht.STEP_Z + 0.4)
	a.place_at(Vector3(deck.x, 0, deck.z), 0.0)
	await _wait(0.3)
	check(absf(a.origin.position.y) < 0.001, "hot tub: walking out puts Alice back at ground level")

	# The secret room behind the lounge's middle bookshelf. Locked, the shelf can't be taken hold
	# of and nothing of the room is drawn from the lounge.
	var asr: Node = a.modules["sr"]
	var bsr: Node = b.modules["sr"]
	var secret_rect: Rect2 = a.mansion.rooms["Secret Room"]
	var secret_drawn := func(m: Node) -> Vector2i:
		var n := Vector2i.ZERO
		for v in m.mansion.find_children("*", "GeometryInstance3D", true, false):
			var sv := v as GeometryInstance3D
			var at: Vector3 = (sv.global_transform * sv.get_aabb()).get_center()
			if sv.visible and secret_rect.has_point(Vector2(at.x, at.z)) and at.y < Upstairs.TOP - 0.5:   # not the hallway over it
				n.x += 1
				n.y += 1 if sv.layers != 0 else 0
		return n
	a.place_at(Vector3(-16.5, 0, -3.5), 0.0)
	await _wait(0.4)
	var sd: Vector2i = secret_drawn.call(a)
	var shelf_front: Vector3 = asr.shelf.to_global(Vector3(0.9, 1.2, 0.21))
	check(sd.x > 3 and sd.y == 0 and asr.door_distance(shelf_front) == INF and not asr.unlocked and not bsr.unlocked,
		"secret room: locked, the shelf can't be pulled and none of the room is drawn from the lounge (%d of %d)" % [sd.y, sd.x])
	var lights_ok := true
	for l in a.find_children("*", "Light3D", true, false):
		var lm: int = (l as Light3D).light_cull_mask
		if lm != Kit.VIS_SECRET and lm & Kit.VIS_SECRET != 0:
			lights_ok = false
	check(lights_ok, "secret room: no light but its own lamp reaches its layer")
	# The book starts in one of the free spots on the three shelves; dropped onto a spot on an
	# outer shelf, it stays there (their shelves collide too).
	var start_ok := false
	for k in a.mansion.BOOK_SLOTS.size():
		start_ok = start_ok or asr.book.global_position.distance_to(asr.slot_xf(k).origin) < 0.03
	var slot0: Transform3D = asr.slot_xf(0)
	a.modules["pr"].place(asr.book, Transform3D(slot0.basis, slot0.origin + Vector3(0, 0.03, 0)))
	asr.book.freeze = false
	await _wait(1.0)
	check(start_ok and asr.book.global_position.distance_to(slot0.origin) < 0.015,
		"secret room: the book starts in a free spot, and stands on the west shelf when put there (%.3f off)" % asr.book.global_position.distance_to(slot0.origin))
	# Alice takes the two-tone book off the shelf and opens it: both see it open.
	var book: Node3D = asr.book
	var bbook: Node3D = bsr.book
	var book_h := _hand(a)
	book_h.global_position = book.to_global(Vector3(0, 0.05, 0.13))
	a.try_grab(book_h)
	check(book_h.held == book, "secret room: Alice takes the book off the shelf by its spine")
	book_h.global_position += Vector3(0, -0.2, 0.6)
	a.modules["pr"].prop_trigger(book, book_h)
	await _wait(0.6)
	var to_eye: Vector3 = (a.camera.global_position - book.global_position).normalized()
	check(asr._open and bsr._open and asr._keypad.visible and book.global_basis.x.dot(to_eye) > 0.9,
		"secret room: the book opens for both (keypad showing), turned to face Alice (%.2f)" % book.global_basis.x.dot(to_eye))
	asr.type_code("12345")
	await _wait(0.4)
	check(not asr.unlocked and not bsr.unlocked, "secret room: a wrong code does nothing")
	asr.type_code("69420")
	await _wait(0.8)
	check(asr.unlocked and bsr.unlocked and absf(asr.angle - asr.CRACK) < 0.002 and absf(bsr.angle - bsr.CRACK) < 0.002,
		"secret room: 69420 unlocks it and the shelf springs open a crack for both (%.3f, %.3f)" % [asr.angle, bsr.angle])
	sd = secret_drawn.call(a)
	check(sd.y > 0, "secret room: through the crack the room is drawn (%d of %d)" % [sd.y, sd.x])
	a.release(book_h)
	await _wait(0.4)
	check(not asr._open and not bsr._open, "secret room: let go of, the book closes for both")
	asr.set_home_slot(asr.DOOR_SLOT)
	await _wait(0.4)
	check(bbook.global_position.distance_to(book.home.origin) < 0.03, "secret room: the book back on its shelf for Bob too")
	# Alice pulls the shelf open by its front edge, 80 degrees past the crack; Bob sees it swing.
	var dh := _hand(a)
	dh.global_position = asr.shelf.to_global(Vector3(0.9, 1.2, 0.23))
	a.try_grab(dh)
	var hinge: Vector3 = asr.door.global_position
	var p0 := dh.global_position
	for k in 8:
		dh.global_position = hinge + (p0 - hinge).rotated(Vector3.UP, -1.4 * (k + 1) / 8.0)
		await _wait(0.05)
	await _wait(0.5)
	check(dh.held == asr.door and absf(asr.angle - asr.CRACK - 1.4) < 0.03 and absf(bsr.angle - asr.CRACK - 1.4) < 0.05,
		"secret room: Alice pulls the shelf open, Bob sees it swing (%.2f, %.2f)" % [asr.angle, bsr.angle])
	check(book.global_position.distance_to(book.home.origin) < 0.03 and bbook.global_position.distance_to(book.home.origin) < 0.05,
		"secret room: the book on its shelf swings with it")
	a.release(dh)
	b.place_at(Vector3(-17.0, 0, -11.0), 0.0)
	await _wait(0.5)
	sd = secret_drawn.call(b)
	check(b.mansion.room_at(b.camera.global_position) == "Secret Room" and sd.y == sd.x,
		"secret room: Bob walks in and all of it is drawn (%d of %d)" % [sd.y, sd.x])
	# Put back on the open shelf (another of its spots), the book goes round with it as it shuts.
	a.modules["pr"].place(book, asr.slot_xf(3))
	book.freeze = false
	await _wait(0.5)
	# Alice pushes it shut and lets go: it latches and locks for both, and the room is hidden.
	a.try_grab(dh)
	for k in 8:
		dh.global_position = hinge + (dh.global_position - hinge).rotated(Vector3.UP, 1.45 / 8.0)
		await _wait(0.05)
	a.release(dh)
	await _wait(0.5)
	sd = secret_drawn.call(a)
	check(not asr.unlocked and not bsr.unlocked and asr.angle == 0.0 and bsr.angle < 0.001 and sd.y == 0,
		"secret room: pushed shut, it locks for both and is hidden again (%.3f, %d drawn)" % [bsr.angle, sd.y])
	check(book.global_position.distance_to(asr.slot_xf(3).origin) < 0.03,
		"secret room: a book put back on the open shelf went round with it (%.3f off)" % book.global_position.distance_to(asr.slot_xf(3).origin))
	# Shut in, Bob presses EXIT: it unlocks and swings open for both, then comes to rest.
	check(bsr._exit_b.press(), "secret room: Bob presses EXIT inside")
	await _wait(3.0)
	check(asr.unlocked and bsr.unlocked and bsr.angle > 0.4 and absf(asr.angle - bsr.angle) < 0.01 and not bsr._swinging,
		"secret room: EXIT opens it and it swings to a stop for both (%.2f, %.2f)" % [asr.angle, bsr.angle])
	# Pushed back and let go while moving, it swings on a little the same way.
	dh.global_position = asr.shelf.to_global(Vector3(0.9, 1.2, 0.23))
	a.try_grab(dh)
	var at_grab: float = asr.angle
	for k in 6:
		dh.global_position = hinge + (dh.global_position - hinge).rotated(Vector3.UP, 0.06)
		await _wait(0.05)
	a.release(dh)
	var at_release: float = asr.angle
	await _wait(2.0)
	check(dh.held == null and at_release < at_grab - 0.2 and asr.angle < at_release - 0.05 and asr.angle > 0.1 and not asr._swinging,
		"secret room: let go while pushing it, it swings on a little (%.2f let go, stops at %.2f)" % [at_release, asr.angle])
	# Flung hard, it hits its stop and bounces back a little, the same for Bob.
	asr.fling(3.0)
	var hit_stop := false
	var until := Time.get_ticks_msec() + 1500
	while Time.get_ticks_msec() < until and not hit_stop:
		await process_frame
		hit_stop = asr.angle >= asr.MAX_OPEN - 0.001
	await _wait(2.5)
	check(hit_stop and asr.angle < asr.MAX_OPEN - 0.03 and asr.angle > 1.2 and absf(bsr.angle - asr.angle) < 0.01,
		"secret room: flung open, it bounces off its stop and settles (%.2f, Bob %.2f)" % [asr.angle, bsr.angle])
	# The cellar's secret bottle: Alice takes hold of it and twists it a quarter turn and more;
	# the guest puts on her second outfit for both, and Bob's bottle turns too.
	var sbot: MeshInstance3D = asr.bottle
	var sbax: Vector3 = sbot.global_basis.y.normalized()
	var sbh := _hand(a)
	sbh.global_position = sbot.global_transform * Vector3(0, 0.27, 0)
	var sbbase := Basis.looking_at(-sbax, Vector3.UP)
	sbh.global_basis = sbbase
	a.try_grab(sbh)
	var b_turn0: float = bsr._bottle_a
	for k in 11:
		sbh.global_basis = Basis(sbax, deg_to_rad(10.0 * (k + 1))) * sbbase
		await process_frame
	await _wait(1.0)
	check(sbh.held != null and asr.guest.outfit.worn == 1 and bsr.guest.outfit.worn == 1 and absf(bsr._bottle_a - b_turn0 - PI / 2.0) < 0.02,
		"secret room: twisting the secret bottle a quarter turn puts the guest's next outfit on for both, and Bob's bottle turns (%d, %d, %.2f)" % [asr.guest.outfit.worn, bsr.guest.outfit.worn, bsr._bottle_a - b_turn0])
	a.release(sbh)
	asr.guest.outfit.set("wearing", 0.0)
	await _wait(0.5)
	check(bsr.guest.outfit.worn == 0, "secret room: the first outfit back on from the Tune page, for Bob too")
	# Eye contact (guest_look.gd) with another player: Bob in front of her is someone she can
	# look at (by his peer id; an id once broke the check for "me"), and with Alice left out she
	# looks at him.
	var sg: Node3D = asr.guest
	sg._still = true   # (held at her clip's start, facing ahead: elsewhere in it she turns away)
	sg._ap.seek(0.0, true)
	var sg_ahead: Vector3 = sg.global_position + sg.global_basis.z * 1.3
	b.place_at(Vector3(sg_ahead.x, 0, sg_ahead.z), sg.global_rotation.y + PI)
	await _wait(0.6)
	var sl: Node = sg.look
	var sl_people: Callable = sl.people
	var bob_in: Array = (sl_people.call() as Array).filter(func(e: Array) -> bool: return e[0] is int)
	sl.people = func() -> Array: return (sl_people.call() as Array).filter(func(e: Array) -> bool: return e[0] is int)
	var sl_looked: bool = sl.look_now()
	var sl_who: Variant = sl.who()
	sl.people = sl_people
	sg._still = false
	check(bob_in.size() == 1 and sl_looked and sl_who is int and sl_who == bob_in[0][0],
		"secret room: the guest can make eye contact with Bob in front of her (%d other players in the room, looking at %s)" % [bob_in.size(), sl_who])
	b.place_at(Vector3(0, 0, 4.0), 0.0)

	# Up the stair tower behind the open shelf: Alice walks in from the secret room and round
	# and up the spiral, the floor rising smoothly under her (a ramp through the treads' middles),
	# to the hallway at the top.
	var top: float = Upstairs.TOP
	a.place_at(Vector3(-17.5, 0, -15.6), 0.0)
	await _wait(0.2)
	await _walk(a, Vector2(-17.5, -17.6))
	check(a.mansion.room_at(a.camera.global_position) == "Stair Tower" and a.floor_level == 0.0,
		"stairs: Alice walks through the temple doorway into the tower")
	var climb := PackedFloat32Array()
	var u: float = PI / 2.0
	var tw: Vector2 = Upstairs.TOWER
	var door_top: float = PI / 2.0 + 2.0 * TAU   # the top doorway, over the bottom one
	while u < door_top:
		u = minf(u + 0.06, door_top)
		climb.append_array(await _walk(a, tw + Vector2(cos(u), sin(u)) * 1.35))   # the walking line, half way out
	var biggest := 0.0
	var drop := 0.0
	for i in range(1, climb.size()):
		biggest = maxf(biggest, climb[i] - climb[i - 1])
		drop = maxf(drop, climb[i - 1] - climb[i])
	check(drop == 0.0 and biggest < 0.06 and climb.size() > 100 and absf(a.floor_level - top) < 0.001,
		"stairs: round and up the spiral, the floor rises smoothly to the top (%.3f m, %d steps, biggest %.3f, drop %.3f)" % [a.floor_level, climb.size(), biggest, drop])
	await _walk(a, Vector2(-17.5, -16.0))
	await _walk(a, Vector2(-17.5, -10.0))
	check(a.mansion.room_at(a.camera.global_position) == "Upper Hall" and a.floor_level == top and absf(a.camera.global_position.y - top - 1.6) < 0.2,
		"stairs: out of the tower into the upper hallway, standing on its floor (eye %.2f m up)" % a.camera.global_position.y)
	await _walk(a, Vector2(-14.5, -10.0))
	check(a.camera.global_position.x < -16.25, "stairs: the hallway's wall stops Alice (%.2f)" % a.camera.global_position.x)
	# From up there the rooms below and the outdoors (out of sight of the arch) aren't drawn.
	await _wait(0.3)
	var rc: Node = a.room_cull
	var out_shown := 0
	for un: Array in rc._rooms[rc._outdoor][3]:
		out_shown += int(un[3])
	var hall_units := 0
	for un: Array in rc._rooms[0][3]:
		hall_units += int(un[3])
	check(_drawn(a.modules["gy"]).y == 0 and hall_units == 0 and out_shown == 0,
		"stairs: from the hallway nothing downstairs or outdoors is drawn (%d Grand Hall, %d outdoor units shown)" % [hall_units, out_shown])
	# Along the hallway and out through the arch onto the balcony.
	await _walk(a, Vector2(-17.5, 5.7))
	await _walk(a, Vector2(0.0, 5.7))
	await _walk(a, Vector2(0.0, 8.0))
	check(a.camera.global_position.z > 7.9 and a.floor_level == top, "stairs: down the hallway and out through the arch onto the balcony")
	await _walk(a, Vector2(0.0, 10.5))
	var rail_z: float = Upstairs.Facade.Z_IN + Upstairs.Facade.BALCONY_D - 0.2
	check(a.camera.global_position.z < rail_z - 0.15 and a.camera.global_position.z > rail_z - 0.6 and a.floor_level == top,
		"balcony: its railing stops Alice (%.2f)" % a.camera.global_position.z)
	a.place_at(Vector3(0.0, top, 8.0), PI)
	await _wait(0.6)
	var bav: Node = b.avatars.values()[0]
	check(bav.head_position().y > top + 1.0, "balcony: Bob sees Alice up on the balcony (her head %.2f m up)" % bav.head_position().y)
	# Bob, on the patio, sees into the hallway through the arch; from the lounge he sees none of it.
	b.place_at(Vector3(0.0, 0, 12.0), 0.0)
	await _wait(0.4)
	var brc: Node = b.room_cull
	var hall_shown := 0
	for un: Array in brc._rooms[brc._east][3]:
		hall_shown += int(un[3])
	# Everything upstairs over the floor just inside the arch is drawn (a mesh merged across both
	# runs of the hallway was once culled as the run south's, out of sight of the arch).
	var inside := Vector3(0.0, top - 0.05, 6.0)
	var arch_meshes := 0
	var arch_hidden := 0
	for v in b.mansion.find_children("*", "GeometryInstance3D", true, false):
		var gv := v as GeometryInstance3D
		var box := gv.global_transform * gv.get_aabb()
		if gv.visible and box.get_center().y > top - 0.08 and box.grow(0.01).has_point(inside):
			arch_meshes += 1
			arch_hidden += int(gv.layers == 0)
	b.place_at(Vector3(-11.0, 0, 0.0), PI / 2.0)
	await _wait(0.4)
	var hall_hidden := true
	for ri: int in [brc._east, brc._upper]:
		for un: Array in brc._rooms[ri][3]:
			if un[3]:
				hall_hidden = false
	check(hall_shown > 0 and arch_meshes > 0 and arch_hidden == 0 and hall_hidden,
		"stairs: from the patio the hallway shows through the arch (%d units, %d of %d by the arch hidden); from the lounge none of it" % [hall_shown, arch_hidden, arch_meshes])
	# Bob comes to her: he lands up on the balcony too, not on the patio below it.
	b.travel_to_friend()
	await _wait(0.3)
	var bc := b.camera.global_position
	check(b.floor_level == top and bc.z > 7.1 and bc.z < Upstairs.Facade.Z_IN + Upstairs.Facade.BALCONY_D - 0.1 and absf(bc.x) < 2.1,
		"balcony: Bob travels to Alice and stands on the balcony with her (%.2f, %.2f)" % [bc.x, bc.z])
	# The hookah between the chairs, with two hoses: Alice and Bob sit either side of it.
	var ahk: Node = a.modules["hk"]
	var bhk: Node = b.modules["hk"]
	a.place_at(Vector3(-0.45, top, 8.7), 0.0)
	b.place_at(Vector3(0.45, top, 8.7), 0.0)
	await _wait(0.3)
	# Alice takes hose 0, Bob sees her holding it.
	var hh := _hand(a)
	hh.global_position = ahk.hoses[0].tip.global_position
	a.try_grab(hh)
	await _wait(0.4)
	check(hh.held == ahk.hoses[0].tip and ahk.is_held(0) and bhk.hoses[0].remote == a.my_slot, "hookah: Alice picks up a hose, Bob sees her holding it")
	hh.global_position += Vector3(0.1, 0.4, -0.2)
	await _wait(0.5)
	check(bhk.hoses[0].tip.global_position.distance_to(ahk.hoses[0].tip.global_position) < 0.05, "hookah: the mouthpiece follows her hand for Bob")
	# Bob takes the other one.
	var bhh := _hand(b)
	bhh.global_position = bhk.hoses[1].tip.global_position
	b.try_grab(bhh)
	await _wait(0.4)
	check(bhh.held == bhk.hoses[1].tip and bhk.is_held(1) and ahk.hoses[1].remote == b.my_slot and ahk.hoses[0].remote == -1,
		"hookah: Bob takes the second hose while Alice has the first")
	# Both to their lips at once: both draw (bubbling for both).
	hh.global_position += a.camera.global_transform * ahk.MOUTH - ahk.tip_end(0)
	bhh.global_position += b.camera.global_transform * bhk.MOUTH - bhk.tip_end(1)
	await _wait(1.2)
	var all_draw := true
	for m: Node in [ahk, bhk]:
		for i in 2:
			all_draw = all_draw and m.hoses[i].drawing
	check(all_draw and ahk.any_drawing(), "hookah: Alice and Bob draw on it at the same time, both seen by both")
	# Alice stops after about a second; Bob draws on a few seconds more. Each breathes out a
	# cloud sized to their draw, and the other sees it.
	var puffs_a: int = ahk.puffs
	var puffs_b: int = bhk.puffs
	hh.global_position += Vector3(0.0, -0.3, 0.3)
	await _wait(1.2)
	var alice_k: float = bhk.last_puff_k
	check(not ahk.hoses[0].drawing and not bhk.hoses[0].drawing and bhk.hoses[1].drawing and ahk.puffs == puffs_a + 1 and bhk.puffs == puffs_b + 1,
		"hookah: Alice takes hers away and breathes out a puff, Bob sees it and keeps drawing")
	await _wait(2.0)
	bhh.global_position += Vector3(0.0, -0.3, 0.3)
	await _wait(1.2)
	var bob_k: float = ahk.last_puff_k
	check(ahk.puffs == puffs_a + 2 and bhk.puffs == puffs_b + 2 and alice_k > 0.0 and bob_k > alice_k * 2.0 and bob_k < 0.4,
		"hookah: Bob's longer draw breathes out a bigger cloud (%.3f against Alice's %.3f)" % [bob_k, alice_k])
	check(ahk.cloud_size(0.1) == 0.0 and ahk.cloud_size(0.2) == 0.0 and is_equal_approx(ahk.cloud_size(10.1), 0.5)
		and ahk.cloud_size(20.0) == 1.0 and ahk.cloud_size(60.0) == 1.0,
		"hookah: the cloud grows in step with the draw, from the smallest at 0.2 s to the biggest at 20 s")
	a.release(hh)
	b.release(bhh)
	await _wait(1.5)
	var home_ok := true
	for m: Node in [ahk, bhk]:
		for hs: Variant in m.hoses:
			home_ok = home_ok and hs.tip.transform.origin.distance_to(hs.home.origin) < 0.01 and hs.remote == -1
	check(hh.held == null and bhh.held == null and home_ok, "hookah: let go, both hoses go back to the pipe for both")
	# Pulled too far from the pipe, it slips out of her hand.
	a.try_grab(hh)
	hh.global_position += Vector3(0, 0, -3.0)
	await _wait(0.4)
	check(hh.held == null and not ahk.is_held(0) and bhk.hoses[0].remote == -1, "hookah: pulled too far, the hose slips out of her hand")
	# Back down: placed on the ground, she's on the ground floor again.
	a.place_at(Vector3(0, 0, 2.0), 0.0)
	b.place_at(Vector3(0, 0, 4.0), 0.0)
	await _wait(0.3)
	check(a.floor_level == 0.0 and b.floor_level == 0.0 and absf(a.camera.global_position.y - 1.6) < 0.2,
		"stairs: travelling back down puts them on the ground floor")

	# My room (passthrough) hides the mansion's structure; every node in it must still exist.
	a.set_passthrough(true)
	var all_ok := true
	for n in a.mansion.structure:
		if not is_instance_valid(n) or n.visible:
			all_ok = false
	a.set_passthrough(false)
	for n in a.mansion.structure:
		if not is_instance_valid(n) or not n.visible:
			all_ok = false
	check(all_ok and a.mansion.structure.size() > 0, "my room: passthrough hides and restores the whole structure")

	# Room culling: from the lawn the gym is out of sight (only the hall's back doorway is in
	# view), so none of it is drawn; from inside the gym all of it is.
	a.place_at(Vector3(3.6, 0, 27.0), 0.0)
	await _wait(0.3)
	var gym := _drawn(a.modules["gy"])
	check(gym.x > 0 and gym.y == 0 and a.room_cull.hidden_count > 100, "room culling: from the lawn the gym isn't drawn (%d hidden)" % a.room_cull.hidden_count)
	# On the hot tub deck facing the house: nothing that reaches outdoors is hidden (a lawn strip
	# running under the house used to be, sorted into the games room by its centre).
	a.place_at(Vector3(5.6, 0, 24.7), -0.35)
	await _wait(0.3)
	var outdoor_hidden := 0
	for v in a.mansion.find_children("*", "GeometryInstance3D", true, false):
		var og := v as GeometryInstance3D
		if og.layers == 0 and og.visible and (og.global_transform * og.get_aabb()).end.z > 7.5:
			outdoor_hidden += 1
	check(outdoor_hidden == 0 and a.room_cull.hidden_count > 100, "room culling: from the tub deck nothing outdoors is hidden (%d hidden indoors)" % a.room_cull.hidden_count)
	a.place_at(Vector3(14.0, 0, 0.5), PI / 2)
	await _wait(0.3)
	gym = _drawn(a.modules["gy"])
	check(gym.x > 0 and gym.y == gym.x, "room culling: standing in the gym, all of it is drawn")
	a.room_cull.enabled = false
	check(a.room_cull.hidden_count == 0 and _drawn(a.mansion).y == _drawn(a.mansion).x, "room culling: turned off, everything is drawn")
	a.room_cull.enabled = true
	a.place_at(Vector3(0, 0, 2.0), 0.0)
	await _wait(0.3)

	await _test_jump(a, b)
	await _test_debug(a, b)
	await _test_tune(a)
	await _test_lawn(a, b)

	# Bob leaves (with one of his own songs queued).
	var bob_slot := b.my_slot
	a.modules["jb"]._on_song(1)
	await _wait(0.3)
	b.modules["jb"].enqueue(b.modules["jb"].entry_for(b.modules["jb"].search("other name")[0]))
	await _wait(0.4)
	var had_bobs: bool = a.modules["jb"].queue.size() == 1
	b.leave_room()
	await _wait(1.0)
	check(a.avatars.is_empty() and not a.has_friends(), "Alice sees Bob leave")
	check(had_bobs and a.modules["jb"].queue.is_empty(), "queue: Bob's own song leaves the queue with him")
	_clear_test_music()
	a.modules["jb"].toggle_play()   # nothing left playing at exit
	check(a.is_host(), "Alice is host when alone")
	check(not abb.scores.has(bob_slot), "Bob's basketball score dropped")
	print("\n%d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)
