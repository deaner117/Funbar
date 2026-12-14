extends SceneTree
## Makes the secret room guest's desk fidgets: poses her at the glass desk (secret_desk.gd) with
## guest_poser.gd's own controls (turns, Body, Reach, Curl and Spread), saves them as key frames,
## plays them as sequences and bakes each (guest_anim.bake) into models/npcobserver/baked/, so
## every headset has them as fidgets:
## - desk_hands_lean: she leans over the desk onto both straight arms, back straight, sways her
##   shoulders (or, with SHIMMY_ON, a quick shoulder shimmy: _shimmy_keys), looks up at you, then
##   bends further at her hips;
## - desk_elbows: she leans down onto her elbows, forearms on the glass, hands flat
##   side by side, then props her chin on her right fist;
## - desk_side_lean_right / _left: standing mostly upright, she reaches one straight arm out to the
##   desk, her hip popped the other way with her other hand on it, and sways her shoulders
##   (the left one mirrored);
## - stand_hops (not at the desk): standing, three little hops on the spot, laughing, her head
##   tossed one way and the other, then a last toss of her hair (_hops).
## Each keeps its key frames and steps (guest_anim.bake's "source" meta), so "Edit it" can change
## it on the headset. The desk contact (guest_poser.gd) lays her hands flat and rests her elbows when they play.
## This PC's own key frames, sequence and baked files are kept as they were.
## The ones in OWNERS are the owner's own (changed and baked on the headset, then copied into the
## project): it makes them but doesn't save them over the project's, unless run with --all.
## Run (from the repo root):
##   tools\Godot_v4.7.2-stable_win64_console.exe --headless --xr-mode off --path . -s tests/_desk_fidgets.gd -- --solo
## (--only=stand_hops,desk_elbows makes just those.)

const OUT := "res://models/npcobserver/baked"
## Fidgets the owner changed on the headset, whose project files are theirs now (name -> when).
const OWNERS := {"desk_elbows": "2026-12-10", "desk_side_lean_left": "2026-12-10", "desk_side_lean_right": "2026-12-10", "stand_hops": "2026-12-10"}
const KEEP := ["user://guest_keyframes.jsonl", "user://guest_sequence.json"]
const Desk := preload("res://src/house/secret_desk.gd")
const STRAIGHT := 175.0     # her standing knee (deg)
const BENT := 150.0         # her other knee, relaxed (deg)
const BENT_BACK := 0.06     # that foot behind its hip (m)
const WRIST_UP := 0.035     # a wrist over the glass, its hand flat (m)
const ARM_STRAIGHT := 160.0 # her elbows in the leans on her hands (deg)
const ELBOW_OUT := 30.0     # the elbows pose's elbows pulled out (cm)
## A lean's sway (_sway_keys): her turns one way (deg; the other way the opposite).
const SWAY := {"Chest": Vector3(0, 4, 0), "Upper chest": Vector3(0, 3, 0), "L collarbone": Vector3(0, -4, 0),
	"R collarbone": Vector3(0, 4, 0), "Neck": Vector3(0, -3, 0), "Head": Vector3(0, -3, 0)}
const HANDS_GAP := 0.03      # the elbows pose's hands: their nearest bones apart (m)
const THUMB_ON := 0.02       # a fist's thumb (tip and last joint) out from its fingers' bones (m)
const THUMB_TIP := 0.025     # a thumb's tip past its last joint (m)
const SIDE_ARM := 168.0     # the side lean's arm (deg)
const SIDE_POP := 13.0      # the side lean's hips, tipped up on her standing side (deg)
const SIDE_BODY := Vector3(0.09, 0, 0)   # her hips out that way (m)
## The hops (stand_hops): her crouch (hips down and back, m; leaning ahead, deg; knees pulled
## ahead, cm), her toes and heels off the floor at the top (m) and her toes pointed (deg).
const HOP_DOWN := 0.09
const HOP_BACK := 0.03
const HOP_LEAN := 8.0
const HOP_KNEE := 15.0
const HOP_UP := 0.05
const HOP_TOES := 20.0

var n := 0
var m: Node
var p: Node      # her poser
var an: Node     # her animations
var g: Transform3D
var gi: Transform3D
var cm := 1.0
var top := 1.0
var edge := Vector3.ZERO   # the desk's inner edge straight ahead of her (at its top)
var into := Vector3.ZERO   # across it, away from her (flat)
var left := Vector3.ZERO   # her left (world, flat)
var fwd := Vector3.ZERO    # her ahead (world, flat)
var kept := {}
var stand_ankle := [Vector3.ZERO, Vector3.ZERO]   # each ankle as she stands (world; L, R)
var stand_toe := [0.0, 0.0]     # each foot's toes' height as she stands
var foot_pitch := [0.0, 0.0]    # each foot's heel-to-toe slope as she stands
var baked_before: PackedStringArray = []
var flat_across := 0.07   # the elbows pose's wrists out from her middle (m; _fit_flat)
var flat_turn := 0.0      # its hands' fingers turned in (deg)


func _init() -> void:
	m = load("res://main.tscn").instantiate()
	root.add_child(m)


func _process(_d: float) -> bool:
	n += 1
	if n == 30:
		_keep()
		_make()
		_restore()
		quit()
		return true
	return false


func _keep() -> void:
	for f: String in KEEP:
		if FileAccess.file_exists(f):
			kept[f] = FileAccess.get_file_as_bytes(f)
			DirAccess.remove_absolute(f)
	if DirAccess.dir_exists_absolute("user://guest_baked"):
		baked_before = DirAccess.get_files_at("user://guest_baked")


func _restore() -> void:
	for f: String in KEEP:
		if kept.has(f):
			var w := FileAccess.open(f, FileAccess.WRITE)
			w.store_buffer(kept[f])
			w.close()
		elif FileAccess.file_exists(f):
			DirAccess.remove_absolute(f)
	if DirAccess.dir_exists_absolute("user://guest_baked"):
		for f: String in DirAccess.get_files_at("user://guest_baked"):
			if not baked_before.has(f):
				DirAccess.remove_absolute("user://guest_baked".path_join(f))


func _make() -> void:
	var guest: Node = m.modules["sr"].guest
	p = guest.poser
	p.own_axes = false   # (its turns are about her axes, as when they were made)
	an = guest.anim
	p.pause()
	g = p._sk.global_transform
	gi = g.affine_inverse()
	cm = p._unit() / 100.0
	top = p.desk.top
	left = (g.basis * Vector3(1, 0, 0)).normalized()
	fwd = (g.basis * Vector3(0, 0, 1)).normalized()
	var e: Array = p.desk.edge_near(g * p._bone_o(p._hip))
	edge = e[0]
	into = -(e[1] as Vector3)
	p.save_key()   # 1: as she stands (where each fidget starts and ends)
	for i in 2:
		var l: Array = p._limbs[1 + 2 * i]
		stand_ankle[i] = g * p._bone_o(l[2])
		stand_toe[i] = (g * p._bone_o(_toe(l))).y
		foot_pitch[i] = _pitch(l)
	if _wanted("desk_hands_lean"):
		_bake("desk_hands_lean", _hands_lean(), false)
	if _wanted("desk_elbows"):
		_bake("desk_elbows", _elbows(), false)
	if _wanted("desk_side_lean_right") or _wanted("desk_side_lean_left"):
		var side := _side_lean()
		_bake("desk_side_lean_right", side, false)
		_bake("desk_side_lean_left", side, true)
	if _wanted("stand_hops"):
		_bake("stand_hops", _hops(), false)


## Whether to make fidget name (--only=a,b makes just those).
func _wanted(name: String) -> bool:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			return name in a.substr(7).split(",")
	return true


## Steps [key, blend, hold] from standing, back to standing; baked as name.
func _bake(name: String, keys: Array, mirror: bool) -> void:
	var steps := []
	var twin := {}   # mirrored: each key frame's mirror image, saved as a key frame of its own
	for k: Array in [[1, 0.1, 0.2]] + keys + [[1, 1.5, 0.2]]:
		var key: int = k[0]
		if mirror:
			if not twin.has(key):
				p._show(key - 1)
				p.mirror_pose()
				twin[key] = _save()
			key = twin[key]
		steps.append({"do": "key", "key": key, "blend": k[1], "hold": k[2]})
	p.pause()
	p._show(0)   # (she starts standing as key frame 1)
	an.steps = steps
	an.bake()
	var made: String = an.baked[an.baked.size() - 1]
	var a: Animation = an._baked_anims[made]
	if OWNERS.has(name) and not OS.get_cmdline_user_args().has("--all"):
		print("Desk fidget %s: the owner's own (%s), not saved over it (--all to)" % [name, OWNERS[name]])
		return
	DirAccess.make_dir_recursive_absolute(OUT)
	var err := ResourceSaver.save(a, OUT.path_join(name + ".res"))
	print("Desk fidget %s: %.1f s, %d tracks (%s)" % [name, a.length, a.get_track_count(), error_string(err)])


## Her pose from standing: part turns (deg: bend, turn, tilt), Body (m), Curl and Spread.
func _pose(offs: Dictionary, body := Vector3.ZERO, fing := {}) -> void:
	p.reset_pose()
	for k: String in offs:
		p._off[p._names.find(k)] = offs[k]
	p._body = body
	for k: String in fing:
		p._fing[p._names.find(k)] = fing[k]
	p._pose_all()
	# Her front kept off the desk's edge as the desk contact will (it would push her back as she
	# plays), so her hands and elbows are planted from where she'll be.
	for i in 4:
		var push := _front_push()
		if push.length() < 0.002:
			break
		p._body += Vector3(push.dot(left), push.y, push.dot(fwd))
		p._pose_all()
	_legs()


## Her legs under her, whatever her body does above them, as in a relaxed stand: her left leg
## straight and upright (her weight on it), her right knee a little bent, its foot just behind
## on its toes (mirrored, the other way round). Each ankle where it stood across her (a share of
## a sideways Body move goes into the legs' slant, popping her hip), her body raised or lowered
## so her left ankle stays at the floor, her left foot as flat as standing, her right foot's
## toes on the floor.
func _legs() -> void:
	var drift: float = p._body.x * 0.35
	for i in 2:
		var l: Array = p._limbs[1 + 2 * i]
		var side := "L" if i == 0 else "R"
		var ci: int = p._names.find(side + " calf")
		var ti: int = p._names.find(side + " thigh")
		var fi: int = p._names.find(side + " foot")
		var want: float = STRAIGHT if i == 0 else BENT
		var knee: float = _knee(l)
		if knee < want:
			p._off[ci] = (p._off.get(ci, Vector3.ZERO) as Vector3) - Vector3(want - knee, 0, 0)
			p._pose_all()
		var behind := 0.0 if i == 0 else BENT_BACK
		var across: float = (stand_ankle[i] as Vector3).dot(left) + drift
		for k in 2:
			_newton(ti, func() -> float: return _ahead(l) + behind)
			_newton(ti, func() -> float: return (g * p._bone_o(l[2])).dot(left) - across, Vector3(0, 0, 1))
		if i == 0:
			p._body.y += (stand_ankle[0] as Vector3).y - (g * p._bone_o(l[2])).y
			p._pose_all()
			_newton(fi, func() -> float: return _pitch(l) - (foot_pitch[0] as float))
		else:
			_newton(fi, func() -> float: return (g * p._bone_o(_toe(l))).y - (stand_toe[1] as float))


## One secant step on part i's turn about ax (bend by default) to bring f() to zero (f close
## to linear in it).
func _newton(i: int, f: Callable, ax := Vector3(1, 0, 0)) -> void:
	var o: Vector3 = p._off.get(i, Vector3.ZERO)
	var e0: float = f.call()
	p._off[i] = o + ax * 5.0
	p._pose_all()
	var slope: float = (f.call() - e0) / 5.0
	p._off[i] = o + ax * (clampf(-e0 / slope, -45.0, 45.0) if absf(slope) > 1e-5 else 0.0)
	p._pose_all()


func _knee(l: Array) -> float:
	var a: Vector3 = p._bone_o(l[0])
	var b: Vector3 = p._bone_o(l[1])
	return rad_to_deg((a - b).angle_to(p._bone_o(l[2]) - b))


## How far (m) a leg's ankle is ahead of its hip.
func _ahead(l: Array) -> float:
	return (g * p._bone_o(l[2]) - g * p._bone_o(l[0])).dot(fwd)


## A foot's slope (m up per m ahead), heel (ankle) to toes.
func _pitch(l: Array) -> float:
	var d: Vector3 = g * p._bone_o(_toe(l)) - g * p._bone_o(l[2])
	return d.y / maxf(Vector2(d.x, d.z).length(), 0.01)


func _toe(l: Array) -> int:
	return p._find("CC_Base_%s_ToeBase" % ("L" if l[5] > 0 else "R"))


## How far (world) the desk contact would move her for her front to clear the desk's edge.
func _front_push() -> Vector3:
	var u: float = p._unit()
	var hip: Vector3 = g * p._bone_o(p._hip)
	var most := Vector3.ZERO
	for pt: Array in p._front:
		var b: int = pt[0]
		var gp: Transform3D = p._sk.get_bone_global_pose(b)
		var ahead: Vector3 = (gp.basis.get_rotation_quaternion() * p._rest_q(b).inverse()) * Vector3(0, 0, 1)
		var mv: Vector3 = p.desk.clear(g * (gp.origin + ahead * float(pt[1]) * u), hip, p.BODY_GAP + 0.01)
		if mv.length() > most.length():
			most = mv
	return most


func _arm(side: String) -> Array:
	for l: Array in p._limbs:
		if not l[6] and (float(l[5]) > 0.0) == (side == "L"):
			return l
	return []


## Her wrists (and elbows) reaching: side -> [the wrist's place (world), the elbow's pull (cm,
## her axes)]. How far the worst is from its place (m).
func _plant(hands: Dictionary) -> float:
	for side: String in hands:
		var l := _arm(side)
		p._mov.erase(l[3])
		p._mov.erase(l[4])
	p._pose_all()
	for side: String in hands:
		var l := _arm(side)
		p._mov[l[3]] = (gi * (hands[side][0] as Vector3) - p._bone_o(l[2])) / cm
		p._mov[l[4]] = hands[side][1]
	p._pose_all()
	var worst := 0.0
	for side: String in hands:
		worst = maxf(worst, wrist(side).distance_to(hands[side][0]))
	return worst


## Her hand side turned: its fingers along, its palm facing palm (world).
func _orient(side: String, along: Vector3, palm: Vector3) -> void:
	var h: int = _arm(side)[2]
	var mid: int = p._find("CC_Base_%s_Mid1" % side)
	var q: Quaternion = p._sk.get_bone_global_pose(h).basis.get_rotation_quaternion() * p._rest_q(h).inverse()
	var now := Basis.looking_at(p._bone_o(mid) - p._bone_o(h), q * p._palm(side))
	var want := Basis.looking_at((gi.basis * along).normalized(), (gi.basis * palm).normalized())
	p._turn_global(h, (want * now.inverse()).get_rotation_quaternion())


func wrist(side: String) -> Vector3:
	return g * p._bone_o(_arm(side)[2])


func elbow(side: String) -> Vector3:
	return g * p._bone_o(_arm(side)[1])


## A place on the desk's top: across her (m, + her left) and in from its edge, h over the glass.
func on_top(across: float, inward: float, h: float) -> Vector3:
	var q := edge + left * across + into * inward
	return Vector3(q.x, top + h, q.z)


## Paused, standing as key frame 1, as the pose every change starts from (saving a key frame
## unpaused would take the pose then as that).
func _neutral() -> void:
	p.pause()
	p._show(0)


func _save() -> int:
	p.save_key()
	return p._count()


## Bent forward at her hips by h (deg; her whole body tipped there, her legs kept upright by
## _legs), her lower back arched in by arch (deg; her upper back straight again above it), her
## neck and head lifted so her face stays toward you.
func _hinge(h: float, arch: float) -> Dictionary:
	var tip := h - arch * 0.5
	return {"Whole body": Vector3(h, 0, 0), "Waist": Vector3(-arch, 0, 0), "Chest": Vector3(arch * 0.5, 0, 0),
		"Neck": Vector3(-tip * 0.35, 0, 0), "Upper neck": Vector3(-tip * 0.25, 0, 0), "Head": Vector3(-tip * 0.3, 0, 0)}


## Her elbow's angle (deg; 180 straight).
func _elbow_ang(side: String) -> float:
	var l := _arm(side)
	var b: Vector3 = p._bone_o(l[1])
	return rad_to_deg((p._bone_o(l[0]) - b).angle_to(p._bone_o(l[2]) - b))


## Both hands flat on the glass a little wider than her shoulders, arms straight: the best
## [inward (m), hips back (m)] for a hinge of h, and the places.
func _straight_arms(lean: Dictionary, fing: Dictionary, across: float) -> Dictionary:
	var best := {"score": INF}
	for ii in range(0, 9):
		var inward := 0.06 + ii * 0.035
		for bi in range(0, 9):
			var bz := -bi * 0.03
			_pose(lean, Vector3(0, 0, bz), fing)
			var at := {"L": [on_top(across, inward, WRIST_UP), Vector3(12, 0, 0)],
				"R": [on_top(-across, inward, WRIST_UP), Vector3(-12, 0, 0)]}
			var miss := _plant(at)
			var score := miss + (maxf(ARM_STRAIGHT - _elbow_ang("L"), 0.0) + maxf(ARM_STRAIGHT - _elbow_ang("R"), 0.0)) * 0.002
			if score < best.score:
				best = {"score": score, "miss": miss, "bz": bz, "at": at, "inward": inward}
	return best


## Leaning over the desk onto both straight arms, her back straight, then her weight on one
## hand as she looks up at you, then bent further at her hips with her hands further in.
func _hands_lean() -> Array:
	_neutral()
	var fing := {"L fingers": Vector2(10, 6), "R fingers": Vector2(10, 6)}
	var lean := _hinge(32.0, 8.0)
	var a_fit := _straight_arms(lean, fing, 0.24)
	print("Hands lean: in %.2f m, hips %.2f m, off by %.3f m" % [a_fit.inward, a_fit.bz, a_fit.miss])
	_pose(lean, Vector3(0, 0, a_fit.bz), fing)
	_plant(a_fit.at)
	var a := _save()
	if not SHIMMY_ON:
		var sw := _sway_keys(lean, Vector3(0, 0, a_fit.bz), fing, func() -> void: _plant(a_fit.at))
		return _hands_lean_rest(lean, fing, a, a_fit, _sway_steps(a, sw), [a, 1.4, 1.2])
	var sh := _shimmy_keys(lean, Vector3(0, 0, a_fit.bz), fing, func() -> void: _plant(a_fit.at))
	return _hands_lean_rest(lean, fing, a, a_fit, _shimmy_steps(a, sh), [a, 1.4, 1.0])


## The rest of the hands lean after its shoulder steps: she looks up at you, then bends further.
func _hands_lean_rest(lean: Dictionary, fing: Dictionary, a: int, a_fit: Dictionary, shoulders: Array, first: Array) -> Array:
	var look := lean.duplicate()
	look["Waist"] = (lean.Waist as Vector3) + Vector3(0, 6, 3)
	look["Head"] = (lean.Head as Vector3) + Vector3(-6, 8, -8)
	_pose(look, Vector3(0.035, 0, a_fit.bz), {"L fingers": Vector2(6, 8), "R fingers": Vector2(18, 0)})
	_plant(a_fit.at)
	var b := _save()
	var deep := _hinge(42.0, 12.0)
	var c_fit := _straight_arms(deep, fing, 0.22)
	print("Hands lean deeper: in %.2f m, hips %.2f m, off by %.3f m" % [c_fit.inward, c_fit.bz, c_fit.miss])
	_pose(deep, Vector3(0, 0, c_fit.bz), {"L fingers": Vector2(4, 10), "R fingers": Vector2(4, 10)})
	_plant(c_fit.at)
	var c := _save()
	return [first] + shoulders + [[b, 1.3, 1.8], [a, 1.1, 0.4], [c, 1.3, 1.8], [a, 1.2, 0.5]]


## The best [hinge, hips back] for hands(): bent at her hips, back arched in, elbows on the glass.
func _fit_elbows(hands: Callable, lean_of: Callable, fing: Dictionary) -> Array:
	var best := [INF, 40.0, 0.0, 0.0]
	for hi in range(0, 10):
		var h := 20.0 + hi * 5.0
		for bi in range(0, 8):
			var bz := -bi * 0.05
			_pose(lean_of.call(h), Vector3(0, 0, bz), fing)
			var miss := _plant(hands.call())
			miss += maxf(elbow("L").y - (top + 0.05), 0.0) + maxf(elbow("R").y - (top + 0.05), 0.0)
			var score := miss + h * 0.0004
			if score < best[0]:
				best = [score, h, bz, miss]
	return best


## Down onto her elbows, forearms on the glass and hands loosely together, bent at her hips with
## her back arched in and her head up; then her chin on her right fist; then a glance aside.
func _elbows() -> Array:
	_neutral()
	# Fingers relaxed and a little apart, as a hand lies on a table (curled further, the desk
	# contact lifting each off the glass crossed them like claws).
	var fing := {"L fingers": Vector2(10, 6), "R fingers": Vector2(10, 6), "L thumb": Vector2(10, 0), "R thumb": Vector2(10, 0)}
	var best := _fit_elbows(_elbow_hands, _elbow_lean, fing)
	print("Elbows: hinge %.0f, hips %.2f m, off by %.3f m" % [best[1], best[2], best[3]])
	var lean := _elbow_lean(best[1])
	var body := Vector3(0, 0, best[2])
	_pose(lean, body, fing)
	_fit_flat()
	var a := _save()
	# Her chin on her right fist, that elbow still on the glass: the hand upright in line with
	# its forearm, its fingers curled.
	var fist := fing.merged({"R fingers": Vector2(80, 0)}, true)
	var bc := _fit_elbows(_chin_hands, _chin_lean, fist)
	print("Chin on fist: hinge %.0f, hips %.2f m, off by %.3f m" % [bc[1], bc[2], bc[3]])
	_pose(_chin_lean(bc[1]), Vector3(0, 0, bc[2]), fist)
	_plant(_chin_hands())
	_flat(["L"])
	var h: int = _arm("R")[2]
	p._sk.set_bone_pose_rotation(h, p._sk.get_bone_rest(h).basis.get_rotation_quaternion())
	_fist_thumb("R")
	var b := _save()
	var glance := lean.duplicate()
	glance["Head"] = (lean.Head as Vector3) + Vector3(0, 22, -6)
	glance["Chest"] = (lean.Chest as Vector3) + Vector3(0, 6, 0)
	_pose(glance, body + Vector3(0.03, 0, 0), fing)
	_plant(_elbow_hands())
	_flat(["L", "R"])
	var c := _save()
	return [[a, 1.6, 1.4], [b, 1.3, 2.4], [a, 1.2, 0.6], [c, 1.1, 1.6], [a, 1.0, 0.4]]


## A fist's thumb wrapped across the front of its curled fingers (Curl and Spread can't: they
## swing it about its own knuckle, out from the fist, where it stuck out past the knuckles):
## its tip on the outside of the middle finger's middle bone and its last joint on the index
## finger's (THUMB_ON out from them). Its two end joints bent as much as that takes, its base
## turned to point it there, then rolled about that line to lay its last joint by the index
## finger. Bones set directly (a key frame keeps every bone as posed).
func _fist_thumb(side: String) -> void:
	var b := func(nm: String) -> int: return p._find("CC_Base_%s_%s" % [side, nm])
	var o := func(nm: String) -> Vector3: return p._bone_o(b.call(nm))
	var u: float = p._unit()
	var tip := func() -> Vector3:
		var t2: Vector3 = o.call("Thumb2")
		var t3: Vector3 = o.call("Thumb3")
		return t3 + (t3 - t2).normalized() * THUMB_TIP * u
	# Out of the palm's side (the way the fingers curl), across the hand, and the two places.
	var across: Vector3 = ((o.call("Pinky1") as Vector3) - (o.call("Index1") as Vector3)).normalized()
	var along: Vector3 = ((o.call("Mid1") as Vector3) - (o.call("Hand") as Vector3)).normalized()
	var pn: Vector3 = across.cross(along).normalized()
	if pn.dot((o.call("Mid2") as Vector3) - (o.call("Mid1") as Vector3)) < 0.0:
		pn = -pn
	var at_tip: Vector3 = ((o.call("Mid2") as Vector3) + (o.call("Mid3") as Vector3)) / 2.0 + pn * THUMB_ON * u
	var at_joint: Vector3 = ((o.call("Index2") as Vector3) + (o.call("Index3") as Vector3)) / 2.0 + pn * THUMB_ON * u - across * 0.01 * u
	var t1b: int = b.call("Thumb1")
	var t1: Vector3 = o.call("Thumb1")
	var want: float = at_tip.distance_to(t1)
	# Its end joints bent till it's as long, base to tip, as that (the way that shortens it).
	var ends: Array[int] = [b.call("Thumb2"), b.call("Thumb3")]
	var r0: Array[Quaternion] = [p._sk.get_bone_pose_rotation(ends[0]), p._sk.get_bone_pose_rotation(ends[1])]
	var best := [INF, 0.0]
	for sg: float in [1.0, -1.0]:
		for k in range(0, 19):
			var a := sg * k * 5.0
			for j in 2:
				p._sk.set_bone_pose_rotation(ends[j], Quaternion(p._curl_ax[ends[j]], deg_to_rad(a)) * r0[j])
			var miss: float = absf((tip.call() as Vector3).distance_to(t1) - want)
			if miss < best[0]:
				best = [miss, a]
	for j in 2:
		p._sk.set_bone_pose_rotation(ends[j], Quaternion(p._curl_ax[ends[j]], deg_to_rad(best[1])) * r0[j])
	# Its base turned to point it at its place, then rolled about that line.
	p._turn_global(t1b, Quaternion(((tip.call() as Vector3) - t1).normalized(), (at_tip - t1).normalized()))
	var line: Vector3 = (at_tip - t1).normalized()
	var roll := [INF, 0.0]
	var q1: Quaternion = p._sk.get_bone_pose_rotation(t1b)
	for k in range(0, 36):
		p._sk.set_bone_pose_rotation(t1b, q1)
		p._turn_global(t1b, Quaternion(line, deg_to_rad(k * 10.0)))
		var d: float = (o.call("Thumb3") as Vector3).distance_to(at_joint)
		if d < roll[0]:
			roll = [d, k * 10.0]
	p._sk.set_bone_pose_rotation(t1b, q1)
	p._turn_global(t1b, Quaternion(line, deg_to_rad(roll[1])))
	print("Fist thumb (%s): ends bent %.0f, rolled %.0f; tip off by %.3f m, last joint by %.3f m" % [side, best[1], roll[1],
		(tip.call() as Vector3).distance_to(at_tip) / u, (o.call("Thumb3") as Vector3).distance_to(at_joint) / u])


func _elbow_lean(h: float) -> Dictionary:
	return _hinge(h, 14.0)


func _chin_lean(h: float) -> Dictionary:
	var d := _elbow_lean(h)
	d["Head"] = (d.Head as Vector3) + Vector3(4, -4, 10)
	return d


## Her left forearm on the glass as in _elbow_hands; her right wrist under her chin.
## Both forearms on the glass, the hands flat side by side in front of her, their fingers turned
## in a little toward each other but apart: searched for the narrowest wrists (from her middle,
## each side) and the turn (in from straight across the desk) that keep every bone of one hand
## HANDS_GAP from the other's, with the wrist bent least off its forearm's line. Sets flat_across
## and flat_turn for _elbow_hands and _flat.
func _fit_flat() -> void:
	var best := [INF, 0.07, 0.0, 0.0]
	for ai in range(0, 11):
		var across := 0.06 + ai * 0.01
		for ti in range(0, 15):
			flat_across = across
			flat_turn = ti * 5.0
			_plant(_elbow_hands())
			_flat(["L", "R"])
			var gap := _hands_gap()
			if gap < HANDS_GAP:
				continue
			var dev := 0.0
			for side: String in ["L", "R"]:
				var fore: Vector3 = wrist(side) - elbow(side)
				fore.y = 0.0
				dev = maxf(dev, rad_to_deg(fore.normalized().angle_to(_flat_along(side))))
			var score := dev + (across - 0.06) * 300.0
			if score < best[0]:
				best = [score, across, flat_turn, gap]
	flat_across = best[1]
	flat_turn = best[2]
	_plant(_elbow_hands())
	_flat(["L", "R"])
	print("Elbows' hands: wrists %.2f m out, turned in %.0f deg, %.3f m apart" % [flat_across, flat_turn, _hands_gap()])


## Which way a flat hand's fingers point (world, flat): in across the desk, turned flat_turn
## toward her middle.
func _flat_along(side: String) -> Vector3:
	var s := 1.0 if side == "L" else -1.0
	var t := deg_to_rad(flat_turn)
	return (into * cos(t) - left * s * sin(t)).normalized()


## Those hands turned flat, palms down, fingers as _flat_along.
func _flat(sides: Array) -> void:
	for side: String in sides:
		_orient(side, _flat_along(side), Vector3.DOWN)


## The nearest any bone of her left hand (its fingertips too) comes to any of her right's (m).
func _hands_gap() -> float:
	var pts := [[], []]
	for i in 2:
		var side: String = ["L", "R"][i]
		pts[i].append(wrist(side))
		for f: String in ["Thumb", "Index", "Mid", "Ring", "Pinky"]:
			var prev := Vector3.ZERO
			for j in range(1, 4):
				var o: Vector3 = g * p._bone_o(p._find("CC_Base_%s_%s%d" % [side, f, j]))
				pts[i].append(o)
				if j == 3:
					pts[i].append(o + (o - prev).normalized() * 0.02)
				prev = o
	var d := INF
	for a: Vector3 in pts[0]:
		for b: Vector3 in pts[1]:
			d = minf(d, a.distance_to(b))
	return d


func _chin_hands() -> Dictionary:
	var hands := _elbow_hands()
	# Her chin: ahead of and under her head's bone, as her head is turned.
	var hb: int = p._find("CC_Base_Head")
	var hq: Quaternion = p._sk.get_bone_global_pose(hb).basis.get_rotation_quaternion() * p._rest_q(hb).inverse()
	var chin: Vector3 = g * (p._bone_o(hb) + hq * Vector3(0, -0.07, 0.06) * p._unit())
	hands["R"] = [chin - Vector3.UP * 0.065 + fwd * 0.01 - left * 0.01, Vector3(-ELBOW_OUT * 0.6, -40, 5)]
	return hands


## Wrists in from the edge on the glass, flat_across out from her middle; elbows pulled down and well out to its
## edge, wider than her chest so her upper arms clear her breasts (the arm contact pushes them
## aside where they still touch).
func _elbow_hands() -> Dictionary:
	return {"L": [on_top(flat_across, 0.3, 0.045), Vector3(ELBOW_OUT, -40, 0)], "R": [on_top(-flat_across, 0.3, 0.045), Vector3(-ELBOW_OUT, -40, 0)]}


## Standing beside the desk, mostly upright, her right shoulder rolled forward and that arm out
## straight to its hand flat on the glass; her hip popped out the other way (her weight on her
## left leg) with her left hand on it. Then she sways a little further onto the hand and turns
## her head to you.
## A gentle sway of her shoulders while she leans on her hand(s), to set her breasts moving (the
## jiggle does the rest): her chest twisted SWAY each way from the pose (one shoulder ahead, the
## other back), her head turned back against it to stay on you, the hands kept where they are
## (settle plants them again). The two key frames [one way, the other].
func _sway_keys(offs: Dictionary, body: Vector3, fing: Dictionary, settle: Callable) -> Array:
	var out := []
	var sh := func(side: String) -> float: return (g * p._bone_o(_arm(side)[0])).dot(fwd)
	for sgn: float in [1.0, -1.0]:
		var o := offs.duplicate()
		for k: String in SWAY:
			o[k] = (o.get(k, Vector3.ZERO) as Vector3) + (SWAY[k] as Vector3) * sgn
		_pose(o, body, fing)
		settle.call()
		print("  sway %+.0f: her left shoulder %.3f m ahead of her right" % [sgn, sh.call("L") - sh.call("R")])
		out.append(_save())
	return out


## A quick shoulder shimmy with both hands planted (the hands lean), to start her breasts
## jiggling: each shoulder in turn pushed forward and down toward its hand (SHIMMY: her collarbones
## the most, her chest a little, her hips and waist the other way, her head turned back to stay on
## you and tipped with it), smiling. With her arms near straight her shoulders can't go back, so
## the other one just comes back to the pose. Her arms aren't solved again (that turned her upper
## arms about themselves): each keeps the plane it has in the planted pose, its elbow found from
## its shoulder's new place and its wrist's old one, its upper arm and forearm swung there by the
## least turn, its hand as it was. Key frames: a breath in first, then [left, right] at each of
## SHIMMY_AMP (it dies away). Off for now (SHIMMY_ON): the owner wants more work on it first, so the
## baked desk_hands_lean keeps its sway.
const SHIMMY_ON := false
const SHIMMY := {"L collarbone": Vector3(0, 9, -3), "R collarbone": Vector3(0, 9, 3), "Chest": Vector3(0, 2.5, 0),
	"Upper chest": Vector3(0, 2, 1), "Waist": Vector3(0, -1.2, 0), "Pelvis": Vector3(0, -1, 0.6),
	"Neck": Vector3(0, -2.5, -1), "Head": Vector3(1, -2, -1.5)}
const SHIMMY_AMP := [1.0, 0.6, 0.25]


func _shimmy_keys(offs: Dictionary, body: Vector3, fing: Dictionary, settle: Callable) -> Array:
	_pose(offs, body, fing)
	settle.call()
	var base := {}
	for side: String in ["L", "R"]:
		var l := _arm(side)
		base[side] = {"s": p._bone_o(l[0]), "e": p._bone_o(l[1]), "w": p._bone_o(l[2]),
			"qu": _gq(l[0]), "qf": _gq(l[1]), "qh": _gq(l[2])}
	# Which way each collarbone's turn takes its shoulder forward (her front is +z).
	var fwd_sign := {}
	for side: String in ["L", "R"]:
		var o := offs.duplicate()
		o[side + " collarbone"] = (o.get(side + " collarbone", Vector3.ZERO) as Vector3) + Vector3(0, 5, 0)
		_pose(o, body, fing)
		fwd_sign[side] = signf(p._bone_o(_arm(side)[0]).z - (base[side].s as Vector3).z)
	var out := []
	# A breath in: her chest up, chin up a touch, a smile starting.
	var breath := {"Upper chest": Vector3(-2.5, 0, 0), "Chest": Vector3(-1, 0, 0), "Head": Vector3(-2, 0, 0)}
	var o0 := offs.duplicate()
	for k: String in breath:
		o0[k] = (o0.get(k, Vector3.ZERO) as Vector3) + (breath[k] as Vector3)
	_pose(o0, body, fing)
	_smile("Happy", 0.5)
	_keep_arms(base)
	out.append(_save())
	for amp: float in SHIMMY_AMP:
		for side: String in ["L", "R"]:
			var o := offs.duplicate()
			var sgn := -1.0 if side == "L" else 1.0   # (a turn about -y takes her left shoulder ahead)
			for k: String in SHIMMY:
				var v: Vector3 = SHIMMY[k]
				if k.ends_with("collarbone"):
					# Only the shoulder going forward moves (the other is held by its straight arm).
					if not k.begins_with(side):
						continue
					v = Vector3(v.x, v.y * fwd_sign[side], v.z)
				else:
					v = Vector3(v.x, v.y * sgn, v.z * sgn)
				o[k] = (o.get(k, Vector3.ZERO) as Vector3) + v * amp
			_pose(o, body, fing)
			_smile("Laugh" if amp > 0.9 else "Happy", 0.55 if amp > 0.9 else 0.8)
			var miss := _keep_arms(base)
			var ahead: float = (g * p._bone_o(_arm(side)[0]) - g * (base[side].s as Vector3)).dot(fwd)
			print("  shimmy %s %.2f: that shoulder %.3f m ahead, wrists off by %.3f m" % [side, amp, ahead, miss])
			out.append(_save())
	p.face.default_face()
	return out


## Her rotation of bone b (skeleton space).
func _gq(b: int) -> Quaternion:
	return p._sk.get_bone_global_pose(b).basis.get_rotation_quaternion()


## Each arm into the plane it had in base (from _shimmy_keys) with its wrist where it was there:
## the elbow found from the shoulder's place now, the upper arm and forearm swung from base by
## the least turn, the hand turned as it was. How far the worse wrist is from its place (m).
func _keep_arms(base: Dictionary) -> float:
	var worst := 0.0
	for side: String in ["L", "R"]:
		var l := _arm(side)
		var b: Dictionary = base[side]
		var s0: Vector3 = b.s
		var e0: Vector3 = b.e
		var w0: Vector3 = b.w
		var l1 := s0.distance_to(e0)
		var l2 := e0.distance_to(w0)
		var s: Vector3 = p._bone_o(l[0])
		var d: Vector3 = w0 - s
		var dl := clampf(d.length(), absf(l1 - l2) + 1e-4, l1 + l2 - 1e-4)
		var dn: Vector3 = d.normalized()
		var along0 := (w0 - s0).normalized()
		var perp := (e0 - s0) - along0 * (e0 - s0).dot(along0)
		perp = (perp - dn * perp.dot(dn)).normalized()
		var x := (l1 * l1 - l2 * l2 + dl * dl) / (2.0 * dl)
		var e: Vector3 = s + dn * x + perp * sqrt(maxf(l1 * l1 - x * x, 0.0))
		var want_u := Quaternion((e0 - s0).normalized(), (e - s).normalized()) * (b.qu as Quaternion)
		p._turn_global(l[0], want_u * _gq(l[0]).inverse())
		var e_now: Vector3 = p._bone_o(l[1])
		var want_f := Quaternion((w0 - e0).normalized(), (s + dn * dl - e_now).normalized()) * (b.qf as Quaternion)
		p._turn_global(l[1], want_f * _gq(l[1]).inverse())
		p._turn_global(l[2], (b.qh as Quaternion) * _gq(l[2]).inverse())
		worst = maxf(worst, (g * p._bone_o(l[2])).distance_to(g * w0))
	return worst


## Steps for the shimmy from key frame a and back to it (keys from _shimmy_keys: the breath, then
## left and right at each amplitude): a breath in, then quick, eased swings, a little slower as
## it dies away, and an easy settle back into the pose.
func _shimmy_steps(a: int, sh: Array) -> Array:
	var st := [[sh[0], 0.45, 0.1]]
	for i in range(1, sh.size()):
		st.append([sh[i], 0.15 if i == 1 else 0.17 + 0.012 * i, 0.0])
	return st + [[a, 0.4, 0.6]]


## Steps for a sway from key frame a and back to it: twice each way, eased, no holds.
func _sway_steps(a: int, sw: Array) -> Array:
	return [[sw[0], 0.6, 0.0], [sw[1], 0.75, 0.0], [sw[0], 0.75, 0.0], [sw[1], 0.75, 0.0], [a, 0.6, 0.6]]


func _side_lean() -> Array:
	_neutral()
	var hip0: Vector3 = g * p._bone_o(p._hip)
	var q := Vector2(hip0.x, hip0.z) - Desk.CENTRE
	var a_her := atan2(-q.x, q.y)
	var fing := {"R fingers": Vector2(6, 10), "L fingers": Vector2(25, 4), "L thumb": Vector2(15, 0)}
	var on_hip := func() -> Vector3:
		return g * p._bone_o(p._find("CC_Base_L_Thigh")) + left * 0.07 + Vector3.UP * 0.12 - fwd * 0.02
	var best := {"score": INF}
	for ai in range(1, 9):
		for sgn: float in [1.0, -1.0]:
			var ang := a_her + sgn * ai * 0.07
			for ri in range(0, 4):
				var w := Desk.CENTRE + Desk.dir(ang) * (Desk.INNER + 0.06 + ri * 0.05)
				var spot := Vector3(w.x, top + 0.02, w.y)
				if (spot - hip0).dot(left) > -0.1:
					continue
				for t: float in [3.0, 6.0, 9.0, 12.0]:
					_pose(_side_turns(t, 0.0), SIDE_BODY, fing)
					var miss := _plant({"R": [spot, Vector3(-15, 0, 0)], "L": [on_hip.call(), Vector3(30, 0, -15)]})
					var score := miss + absf(SIDE_ARM - _elbow_ang("R")) * 0.001 + t * 0.002
					if score < best.score:
						best = {"score": score, "miss": miss, "spot": spot, "t": t}
	print("Side lean: tilt %.0f, off by %.3f m, elbow %.0f" % [best.t, best.miss, _elbow_ang("R")])
	var spot: Vector3 = best.spot
	_pose(_side_turns(best.t, 0.0), SIDE_BODY, fing)
	_plant({"R": [spot, Vector3(-15, 0, 0)], "L": [on_hip.call(), Vector3(30, 0, -15)]})
	print("Side lean: hand off by %.3f m, elbow %.0f" % [wrist("R").distance_to(spot), _elbow_ang("R")])
	_side_hands(spot)
	var a := _save()
	var sw := _sway_keys(_side_turns(best.t, 0.0), SIDE_BODY, fing, func() -> void:
		_plant({"R": [spot, Vector3(-15, 0, 0)], "L": [on_hip.call(), Vector3(30, 0, -15)]})
		_side_hands(spot))
	_pose(_side_turns(best.t + 3.0, 10.0), SIDE_BODY + Vector3(0.015, 0, 0), fing)
	_plant({"R": [spot, Vector3(-15, 0, 0)], "L": [on_hip.call(), Vector3(30, 0, -15)]})
	print("Side lean: hand off by %.3f m" % wrist("R").distance_to(spot))
	_side_hands(spot)
	var b := _save()
	return [[a, 1.5, 1.6]] + _sway_steps(a, sw) + [[b, 1.3, 2.0], [a, 1.2, 1.2]]


## Her right hand flat on the glass, its fingers pointing on from her arm; her left on her hip,
## its palm against it, its fingers down and ahead.
func _side_hands(spot: Vector3) -> void:
	var sh: Vector3 = g * p._bone_o(_arm("R")[0])
	var along := Vector3(spot.x - sh.x, 0, spot.z - sh.z).normalized()
	_orient("R", along, Vector3.DOWN)
	_orient("L", (fwd * 0.5 - Vector3.UP).normalized(), -left)


## Her upper body swayed t (deg) toward her right hand, her head kept near upright (turned
## toward you by look), her right shoulder rolled forward and down, her hips tipped up on the
## left (her weight on that leg).
func _side_turns(t: float, look: float) -> Dictionary:
	return {"Pelvis": Vector3(0, 0, SIDE_POP), "Waist": Vector3(3, 0, t), "Chest": Vector3(0, 0, t * 0.4),
		"R collarbone": Vector3(0, 18, 8), "Neck": Vector3(0, look * 0.4, -t * 0.5),
		"Head": Vector3(-3, look * 0.6, -t * 0.7)}


## stand_hops: standing, three little hops on the spot (down into a crouch, up off the floor on
## pointed toes, down into the crouch again), laughing, her arms out a little and bouncing; her
## head swung over to her right on the second hop and tossed back to her left on the third,
## then a last toss of her hair as she straightens up (her head flicked back over to her
## right, chin up), smiling at you. The bounce of her breasts is the jiggle's
## (guest_poser.gd), from her going up and down. (Her hair is fixed to her head, so a toss of
## it is her head's.)
func _hops() -> Array:
	_neutral()
	var crouch := {"Whole body": Vector3(HOP_LEAN, 0, 0), "Neck": Vector3(-HOP_LEAN * 0.5, 0, 0),
		"Head": Vector3(-HOP_LEAN * 0.5, 0, 0)}
	_hop_arms(crouch, 10.0, 8.0, -25.0)
	_hop_crouch(crouch)
	_smile("Laugh", 0.6)
	var c := _save()
	var tops := []
	for head: Array in [[Vector3(-5, 0, 0), Vector3(-6, 0, 0)], [Vector3(-2, 6, 8), Vector3(-3, 8, 14)],
			[Vector3(-8, -6, -8), Vector3(-10, -10, -16)]]:
		var air := {"Upper chest": Vector3(-4, 0, 0), "Neck": head[0], "Head": head[1],
			"L foot": Vector3(HOP_TOES, 0, 0), "R foot": Vector3(HOP_TOES, 0, 0)}
		_hop_arms(air, -8.0, 20.0, -40.0)
		_hop_air(air)
		_smile("Laugh", 0.9)
		tops.append(_save())
	# The last toss: standing again, her head flicked back over to her right, chin up, her
	# shoulders back.
	var toss := {"Upper chest": Vector3(-3, 0, 0), "Neck": Vector3(-6, 6, 8), "Head": Vector3(-12, 10, 16)}
	_hop_arms(toss, 4.0, 6.0, -12.0)
	_pose_stand(toss)
	_smile("Happy", 1.0)
	var t := _save()
	p.face.default_face()
	return [[c, 0.45, 0.0], [tops[0], 0.2, 0.0], [c, 0.2, 0.0], [tops[1], 0.2, 0.0], [c, 0.2, 0.0],
		[tops[2], 0.2, 0.0], [c, 0.24, 0.05], [t, 0.4, 0.9]]


## Her arms in offs: upper arms back by back (deg; ahead if less than 0) and out to her sides by
## out, her elbows bent by bend (less than 0 bends them).
func _hop_arms(offs: Dictionary, back: float, out: float, bend: float) -> void:
	offs["L upper arm"] = Vector3(back, 0, out)
	offs["R upper arm"] = Vector3(back, 0, -out)
	offs["L forearm"] = Vector3(bend, 0, 0)
	offs["R forearm"] = Vector3(bend, 0, 0)


## Her pose from standing with her legs as they stand (no Body move).
func _pose_stand(offs: Dictionary) -> void:
	p.reset_pose()
	for k: String in offs:
		p._off[p._names.find(k)] = offs[k]
	p._pose_all()


## Crouched: her hips HOP_DOWN lower and HOP_BACK back, her feet where they stood (each reached
## there, its knee pulled ahead), flat as they stood.
func _hop_crouch(offs: Dictionary) -> void:
	_pose_stand(offs)
	p._body = Vector3(0, -HOP_DOWN, -HOP_BACK)
	p._pose_all()
	for k in 3:
		for i in 2:
			var l: Array = p._limbs[1 + 2 * i]
			p._mov.erase(l[3])
			p._mov.erase(l[4])
		p._pose_all()
		for i in 2:
			var l: Array = p._limbs[1 + 2 * i]
			p._mov[l[3]] = (gi * (stand_ankle[i] as Vector3) - p._bone_o(l[2])) / cm
			p._mov[l[4]] = Vector3(0, 0, HOP_KNEE)
		p._pose_all()
		for i in 2:
			var l: Array = p._limbs[1 + 2 * i]
			var fi: int = p._names.find(("L" if i == 0 else "R") + " foot")
			_newton(fi, func() -> float: return _pitch(l) - (foot_pitch[i] as float))
	for i in 2:
		var l: Array = p._limbs[1 + 2 * i]
		print("Hops crouch: %s ankle off by %.3f m, knee %.0f, foot slope %.2f (stood %.2f)" % [
			"L" if i == 0 else "R", (g * p._bone_o(l[2])).distance_to(stand_ankle[i]), _knee(l), _pitch(l), foot_pitch[i]])


## In the air: her lowest toes and heels HOP_UP off the floor.
func _hop_air(offs: Dictionary) -> void:
	_pose_stand(offs)
	for k in 2:
		var low := INF
		for i in 2:
			var l: Array = p._limbs[1 + 2 * i]
			low = minf(low, (g * p._bone_o(_toe(l))).y - (stand_toe[i] as float))
			low = minf(low, (g * p._bone_o(l[2])).y - (stand_ankle[i] as Vector3).y)
		p._body.y += HOP_UP - low
		p._pose_all()
	print("Hops top: her hips up %.3f m" % p._body.y)


## Her face: expression name at amount a.
func _smile(name: String, a: float) -> void:
	var f: Node = p.face
	f._expr = f._expr_names().find(name)
	f._apply_expr(a)
