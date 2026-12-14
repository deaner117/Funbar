extends "res://tests/_desk_fidgets.gd"
## Makes the secret room guest's layered fidgets: natural ones, where many parts of her move at
## once, each a little after the one that leads, and overshoot and settle back (the way her own
## clip moves), not whole key frames blended in step.
##
## How: a fidget is a list of beats, each [time, {part: turn (deg, her axes), ...}]: from that
## time each part named heads for that turn (parts not named keep theirs). Each part follows on a
## spring of its own (SPRINGS: how quick, how bouncy, how late it starts), so her hips lead and
## her chest, shoulders, arms and hands follow a little later and a little looser, or her eyes
## and head lead a turn and her body follows; a fast spring with little damping overshoots and
## comes back. Beside the guest_poser parts there are:
## - "Body": her body moved (m, her axes; her legs keep her feet planted, _legs);
## - "L reach" / "R reach": a hand put somewhere: [weight 0 to 1, anchor bone, place (m), elbow
##   pull (cm)], the wrist's place blended from where her arm has it
##   to there by the weight (a spring too); the place is from the anchor bone along her own axes
##   (x her left, y up, z ahead);
## - "L wrist" / "R wrist": after the hand is put somewhere, [how far its hand turns to line up with
##   its forearm (0 to 1), then how far it lifts toward the ceiling (deg), 0]: a straight wrist
##   (Reach keeps the hand's turn from before, so "L hand" alone can't straighten it);
## - "face:<expression>": an expression's weight (guest_face PRESETS), several mixed;
## - "blink": her eyes shut and open again at each time listed (BLINK s).
## Every frame (BAKE_FPS) is posed with the poser's own controls and kept, then made into an
## Animation as guest_anim.bake does (rerooted between her ankles, her face as blend shapes) and
## saved into models/npcobserver/baked/ like the desk fidgets, so every headset has them. Its
## "source" (for "Edit it" on the headset) is a key frame per beat (her pose there, still) with
## eased steps between: a simpler version to start from.
##
## Run (from the repo root):
##   tools\Godot_v4.7.2-stable_win64_console.exe --headless --xr-mode off --path . -s tests/_layered_fidgets.gd -- --solo
## (--only=stand_glance_back makes just that one.)

const BLINK := 0.17   # s: shut and open again
const SUB := 4        # spring steps a frame
const FPS := 30.0     # (guest_anim.BAKE_FPS)

## Each part's spring: [hz, damping (1 no overshoot, less overshoots), delay (s) after its beat].
const SPRINGS := {
	"Body": [1.5, 0.85, 0.0], "Whole body": [1.6, 0.8, 0.04], "Pelvis": [1.8, 0.75, 0.0],
	"Waist": [2.0, 0.7, 0.05], "Chest": [2.2, 0.62, 0.09], "Upper chest": [2.4, 0.6, 0.13],
	"Neck": [2.6, 0.6, 0.1], "Upper neck": [2.8, 0.58, 0.08], "Head": [3.0, 0.55, 0.05],
	"Eyes": [7.0, 0.9, 0.0], "Jaw": [5.0, 0.8, 0.0],
	"collarbone": [2.6, 0.55, 0.12], "upper arm": [2.0, 0.5, 0.17], "forearm": [2.3, 0.48, 0.22],
	"hand": [2.8, 0.45, 0.27], "fingers": [3.0, 0.6, 0.28], "thumb": [3.0, 0.6, 0.28],
	"reach": [2.2, 0.62, 0.1], "face": [3.0, 0.9, 0.0],
}

var _st := {}   # channel -> [value, velocity]
var _face_keys := {}


func _make() -> void:
	var guest: Node = m.modules["sr"].guest
	p = guest.poser
	p.own_axes = false
	an = guest.anim
	p.pause()
	g = p._sk.global_transform
	gi = g.affine_inverse()
	cm = p._unit() / 100.0
	top = p.desk.top
	left = (g.basis * Vector3(1, 0, 0)).normalized()
	fwd = (g.basis * Vector3(0, 0, 1)).normalized()
	p.save_key()   # 1: as she stands
	for i in 2:
		var l: Array = p._limbs[1 + 2 * i]
		stand_ankle[i] = g * p._bone_o(l[2])
		stand_toe[i] = (g * p._bone_o(_toe(l))).y
		foot_pitch[i] = _pitch(l)
	# (stand_neck_roll is left out for now: the owner wants more work on it first.)
	for f: Array in [["stand_glance_back", _glance_back()], ["stand_hair_tuck", _hair_tuck()], ["stand_giggle", _giggle()],
			["stand_hip_sway", _hip_sway()]]:
		if _wanted(f[0]):
			_layered(f[0], f[1][0], f[1][1], f[1][2])


func _spring_of(ch: String) -> Array:
	if SPRINGS.has(ch):
		return SPRINGS[ch]
	if ch.begins_with("face:"):
		return SPRINGS.face
	for k: String in ["collarbone", "upper arm", "forearm", "hand", "fingers", "thumb", "reach"]:
		if ch.ends_with(k):
			return SPRINGS[k]
	if ch.ends_with("wrist"):
		return SPRINGS.reach
	return [2.5, 0.7, 0.0]


## A channel's value as a Vector3 (reach channels: their weight in x).
static func _v(x: Variant) -> Vector3:
	if x is Vector3:
		return x
	if x is Vector2:
		return Vector3(x.x, x.y, 0)
	if x is Array:
		return Vector3(float(x[0]), 0, 0)
	return Vector3(float(x), 0, 0)


## Where each channel is heading at time t (each beat's value from its time plus the channel's
## delay, or a delay of its own: [value, delay] in place of the value).
func _targets(beats: Array, t: float) -> Dictionary:
	var out := {}
	for b: Array in beats:
		for ch: String in b[1]:
			var val: Variant = b[1][ch]
			var d: float = _spring_of(ch)[2]
			if val is Array and (val as Array).size() == 2 and (val[1] is float or val[1] is int) and not ch.ends_with("reach"):
				d = float(val[1])
				val = val[0]
			if float(b[0]) + d <= t:
				out[ch] = val
	return out


## The pose at a beat, still (for the editable source): every channel at its target.
func _still(beats: Array, t: float) -> Dictionary:
	var out := {}
	for b: Array in beats:
		if float(b[0]) <= t + 1e-4:
			for ch: String in b[1]:
				var val: Variant = b[1][ch]
				if val is Array and (val as Array).size() == 2 and not ch.ends_with("reach"):
					val = val[0]
				out[ch] = val
	return out


## Steps the springs on to time t, by dt (SUB small steps).
func _step(beats: Array, t: float, dt: float) -> void:
	var tg := _targets(beats, t)
	for ch: String in tg:
		if not _st.has(ch):
			_st[ch] = [Vector3.ZERO, Vector3.ZERO]
	for ch: String in _st:
		var want := _v(tg[ch])   # (a channel once named stays named)
		var sp := _spring_of(ch)
		var w := TAU * float(sp[0])
		var z := float(sp[1])
		var x: Vector3 = _st[ch][0]
		var v: Vector3 = _st[ch][1]
		var h := dt / SUB
		for i in SUB:
			v += (w * w * (want - x) - 2.0 * z * w * v) * h
			x += v * h
		_st[ch] = [x, v]


## Sets her pose from channel values vals (Vector3s) and the reach targets in beats' raw values.
func _apply(vals: Dictionary, raw: Dictionary, blinks: Array, t: float) -> void:
	var offs := {}
	var body := Vector3.ZERO
	var fing := {}
	var faces := {}
	for ch: String in vals:
		var x: Vector3 = vals[ch]
		if ch == "Body":
			body = x
		elif ch.begins_with("face:"):
			faces[ch.substr(5)] = clampf(x.x, 0.0, 1.0)
		elif ch.ends_with("reach") or ch.ends_with("wrist"):
			pass
		elif ch.ends_with("fingers") or ch.ends_with("thumb"):
			fing[ch] = Vector2(x.x, x.y)
		else:
			offs[ch] = x
	_pose(offs, body, fing)
	# Hands put somewhere.
	var hands := {}
	for side: String in ["L", "R"]:
		var ch := side + " reach"
		if not vals.has(ch) or not raw.has(ch):
			continue
		var w := clampf((vals[ch] as Vector3).x, 0.0, 1.2)
		if w < 0.005:
			continue
		var r: Array = raw[ch]
		var ab: int = p._find(str(r[1]))
		var at: Transform3D = g * p._sk.get_bone_global_pose(ab)
		var spot: Vector3 = at.origin + g.basis.orthonormalized() * (r[2] as Vector3)
		var free := wrist(side)
		hands[side] = [free.lerp(spot, w), (r[3] as Vector3) * minf(w, 1.0)]
	if not hands.is_empty():
		_plant(hands)
	for side: String in ["L", "R"]:
		if vals.has(side + " wrist"):
			_straighten(side, vals[side + " wrist"])
	# Her face: the expressions mixed (the most of each shape), then the blinks.
	var f: Node = p.face
	var weights := {}
	for e: String in faces:
		for pr: Array in f.get_script().get_script_constant_map()["PRESETS"]:
			if pr[0] == e:
				for k: String in pr[1]:
					weights[k] = maxf(float(weights.get(k, 0.0)), float(pr[1][k]) * faces[e])
	var shut := 0.0
	for bt: float in blinks:
		var u := (t - bt) / BLINK
		if u >= 0.0 and u <= 1.0:
			shut = maxf(shut, sin(u * PI))
	if shut > 0.0:
		weights["f16"] = maxf(float(weights.get("f16", 0.0)), shut)
		weights["f17"] = maxf(float(weights.get("f17", 0.0)), shut)
	for k: String in _face_keys:
		if not weights.has(k):
			f.set_weight(k, 0.0)
	for k: String in weights:
		f.set_weight(k, weights[k])
		_face_keys[k] = true


## Bakes a layered fidget: beats (see the top), its length (s) and its blinks (s). Saved as name.
func _layered(name: String, beats: Array, length: float, blinks: Array) -> void:
	_st.clear()
	_face_keys.clear()
	p.face.default_face()
	var raw := {}
	for b: Array in beats:
		for ch: String in b[1]:
			if ch.ends_with("reach"):
				raw[ch] = b[1][ch]
	var dt := 1.0 / FPS
	var frames := []
	var nf := int(ceil(length / dt)) + 1
	for i in nf:
		var t := i * dt
		if i > 0:
			_step(beats, t, dt)
		var vals := {}
		for ch: String in _st:
			vals[ch] = _st[ch][0]
		# (a reach's anchor and place are the latest named; its weight is the spring)
		for b: Array in beats:
			if float(b[0]) <= t:
				for ch: String in b[1]:
					if ch.ends_with("reach"):
						raw[ch] = b[1][ch]
		_apply(vals, raw, blinks, t)
		if OS.get_cmdline_user_args().has("--wrist") and i % 6 == 0:
			_wrist_report(t)
		frames.append(_frame())
	var a := _animation(frames, dt)
	# The source to edit on the headset: a key frame per beat, still, with eased steps.
	var steps := [{"do": "key", "key": 1, "blend": 0.1, "hold": 0.2}]
	var last := 0.0
	for bi in beats.size():
		var bt := float(beats[bi][0])
		var st := _still(beats, bt)
		var vals := {}
		for ch: String in st:
			vals[ch] = _v(st[ch])
		_apply(vals, st, [], bt)
		var k := _save()
		var nxt: float = float(beats[bi + 1][0]) if bi + 1 < beats.size() else length
		steps.append({"do": "key", "key": k, "blend": maxf(bt - last, 0.3), "hold": maxf(nxt - bt - maxf(bt - last, 0.3), 0.0) * 0.5})
		last = bt
	p.face.default_face()
	a.set_meta("source", an._source(steps))
	if OWNERS.has(name) and not OS.get_cmdline_user_args().has("--all"):
		print("Layered fidget %s: the owner's own (%s), not saved over it (--all to)" % [name, OWNERS[name]])
		return
	DirAccess.make_dir_recursive_absolute(OUT)
	var err := ResourceSaver.save(a, OUT.path_join(name + ".res"))
	print("Layered fidget %s: %.1f s, %d tracks, %d beats (%s)" % [name, a.length, a.get_track_count(), beats.size(), error_string(err)])


## A hand turned toward lining up with its forearm (x: 0 to 1), then lifted toward the ceiling
## (y deg): see "L wrist" at the top.
func _straighten(side: String, v: Vector3) -> void:
	if absf(v.x) < 0.002 and absf(v.y) < 0.05:
		return
	var l := _arm(side)
	var e: Vector3 = g * p._bone_o(l[1])
	var w: Vector3 = g * p._bone_o(l[2])
	var mid: Vector3 = g * p._bone_o(p._find("CC_Base_%s_Mid1" % side))
	var f := (w - e).normalized()
	var h := (mid - w).normalized()
	var q := Quaternion.IDENTITY.slerp(Quaternion(h, f), clampf(v.x, 0.0, 1.0))
	var h2 := q * h
	var ax := h2.cross(Vector3.UP)
	if ax.length_squared() > 0.0001:
		q = Quaternion(ax.normalized(), deg_to_rad(v.y)) * q
	var gb := Quaternion(g.basis.orthonormalized())
	p._turn_global(l[2], gb.inverse() * q * gb)


## (--wrist) Her left wrist now: how far the hand is bent off straight from the forearm (deg),
## how much of that is toward her thumb, and how far the hand points up.
func _wrist_report(t: float) -> void:
	var l := _arm("L")
	var e: Vector3 = g * p._bone_o(l[1])
	var w: Vector3 = g * p._bone_o(l[2])
	var mid: Vector3 = g * p._bone_o(p._find("CC_Base_L_Mid1"))
	var th: Vector3 = g * p._bone_o(p._find("CC_Base_L_Thumb1"))
	var f := (w - e).normalized()
	var h := (mid - w).normalized()
	var tdir := (th - w) - f * (th - w).dot(f)
	tdir = tdir.normalized()
	print("  wrist t %.1f: off straight %.0f deg, toward thumb %+.0f deg, hand up %+.0f deg, forearm up %+.0f deg" % [t,
		rad_to_deg(f.angle_to(h)), rad_to_deg(asin(clampf(h.dot(tdir), -1, 1))), rad_to_deg(asin(h.y)), rad_to_deg(asin(f.y))])


## Her pose now as guest_anim._bake_frame keeps it, stood between her ankles (_reroot).
func _frame() -> Array:
	var r: Array[Quaternion] = []
	var ps: Array[Vector3] = []
	var sc: Array[Vector3] = []
	var nb: int = p._sk.get_bone_count()
	r.resize(nb)
	ps.resize(nb)
	sc.resize(nb)
	for b in nb:
		r[b] = p._sk.get_bone_pose_rotation(b)
		ps[b] = p._sk.get_bone_pose_position(b)
		sc[b] = p._sk.get_bone_pose_scale(b)
	an._reroot(r, ps)
	return [r, ps, p.face.weights.duplicate(), sc]


## frames into an Animation, as guest_anim.bake makes them.
func _animation(frames: Array, dt: float) -> Animation:
	var sk: Skeleton3D = p._sk
	var a := Animation.new()
	a.length = (frames.size() - 1) * dt
	a.step = dt
	for b in sk.get_bone_count():
		var r_moves := false
		var p_moves := false
		var s_used := false
		for f: Array in frames:
			r_moves = r_moves or not (f[0][b] as Quaternion).is_equal_approx(frames[0][0][b])
			p_moves = p_moves or (f[1][b] as Vector3).distance_to(frames[0][1][b]) > 0.001
			s_used = s_used or not (f[3][b] as Vector3).is_equal_approx(Vector3.ONE)
		var path := NodePath("%s:%s" % [an._sk_path, sk.get_bone_name(b)])
		var tr := a.add_track(Animation.TYPE_ROTATION_3D)
		a.track_set_path(tr, path)
		for i in frames.size() if r_moves else 1:
			a.rotation_track_insert_key(tr, i * dt, frames[i][0][b])
		if p_moves or b == an._root:
			var tp := a.add_track(Animation.TYPE_POSITION_3D)
			a.track_set_path(tp, path)
			for i in frames.size() if p_moves else 1:
				a.position_track_insert_key(tp, i * dt, frames[i][1][b])
		if s_used:
			var ts := a.add_track(Animation.TYPE_SCALE_3D)
			a.track_set_path(ts, path)
			for i in frames.size():
				a.scale_track_insert_key(ts, i * dt, frames[i][3][b])
	var face: Node = p.face
	var used := {}
	for f: Array in frames:
		for k: String in f[2]:
			used[k] = true
	for k: String in used:
		var mi: MeshInstance3D = face.mesh_of(k)
		if mi == null:
			continue
		var tb := a.add_track(Animation.TYPE_BLEND_SHAPE)
		a.track_set_path(tb, NodePath("%s:morph_%s" % [an._clip_root.get_path_to(mi), k.substr(1)]))
		for i in frames.size():
			a.blend_shape_track_insert_key(tb, i * dt, float(frames[i][2].get(k, 0.0)))
	a.optimize()
	return a


# ---------------------------------------------------------------- the fidgets

## stand_glance_back: her weight onto her left hip, then a glance back over her right shoulder
## (her eyes first, her head, then her chest and waist turning after, her right arm swinging
## back a little with it), a blink as she turns back to you, her head coming round a little past
## you and back, a smile, and a breath as she settles.
func _glance_back() -> Array:
	var beats := [
		[0.0, {"Body": Vector3(0.025, 0, 0), "Pelvis": Vector3(0, 2, 4), "Waist": Vector3(0, 0, -2),
			"Chest": Vector3(0, 0, -1.5), "Head": Vector3(0, 0, 3)}],
		[0.7, {"Eyes": [Vector3(0, -22, 0), 0.0], "Head": [Vector3(-3, -32, 4), 0.06], "Neck": [Vector3(0, -12, 0), 0.1],
			"Upper neck": [Vector3(0, -8, 0), 0.1], "Upper chest": [Vector3(0, -9, 0), 0.18], "Chest": [Vector3(0, -7, -1.5), 0.24],
			"Waist": [Vector3(0, -5, -2), 0.32], "Pelvis": [Vector3(0, -2, 4), 0.38],
			"R collarbone": Vector3(0, -6, 0), "R upper arm": Vector3(8, 0, -4), "R forearm": Vector3(-10, 0, 0),
			"L upper arm": Vector3(-4, 0, 3), "L hand": Vector3(0, 0, 6), "R fingers": Vector2(10, 4)}],
		[2.1, {"Eyes": [Vector3(0, 4, 0), 0.0], "Head": [Vector3(1, 6, 2), 0.03], "Neck": [Vector3(0, 2, 0), 0.08],
			"Upper neck": [Vector3(0, 1, 0), 0.08], "Upper chest": [Vector3(0, 1.5, 0), 0.16], "Chest": [Vector3(0, 1, -1), 0.22],
			"Waist": [Vector3(0, 0, -1.5), 0.3], "Pelvis": [Vector3(0, 1, 3), 0.36],
			"R collarbone": Vector3.ZERO, "R upper arm": Vector3(2, 0, 0), "R forearm": Vector3.ZERO,
			"L upper arm": Vector3(-2, 0, 0), "L hand": Vector3.ZERO, "R fingers": Vector2.ZERO, "face:Happy": 0.8}],
		[2.6, {"Eyes": Vector3.ZERO, "Head": Vector3(-2, 0, 3), "Neck": Vector3.ZERO, "Upper neck": Vector3.ZERO}],
		[3.3, {"Upper chest": Vector3(-3, 0, 0), "Chest": Vector3(-1, 0, -1), "R collarbone": Vector3(0, 0, 3),
			"L collarbone": Vector3(0, 0, -3)}],
		[3.9, {"Upper chest": Vector3.ZERO, "Chest": Vector3.ZERO, "R collarbone": Vector3.ZERO, "L collarbone": Vector3.ZERO,
			"face:Happy": 0.4}],
		[4.6, {"Body": Vector3.ZERO, "Pelvis": Vector3.ZERO, "Waist": Vector3.ZERO, "Head": Vector3.ZERO, "R upper arm": Vector3.ZERO,
			"L upper arm": Vector3.ZERO, "face:Happy": 0.0}],
	]
	return [beats, 6.0, [0.62, 2.05, 4.9]]


## stand_hair_tuck: her weight onto her right leg, her head tipping into her right hand as it
## comes up and tucks her hair back behind her ear (her shoulder lifting with it, her chest
## turning a little to that side, her other hand drifting out), a shy look down and back up at
## you with a smile as the hand drops away loosely and swings to rest.
func _hair_tuck() -> Array:
	var head := "CC_Base_Head"
	var beats := [
		[0.0, {"Body": Vector3(-0.02, 0, 0), "Pelvis": Vector3(0, -2, -4), "Waist": Vector3(0, 0, 2), "Chest": Vector3(0, 0, 1)}],
		[0.35, {"R reach": [1.0, head, Vector3(-0.115, 0.045, 0.025), Vector3(-24, 8, 2)], "Head": [Vector3(2, -6, 7), 0.15],
			"Neck": [Vector3(0, -3, 3), 0.12], "R collarbone": [Vector3(0, 0, -5), 0.2], "Upper chest": [Vector3(0, -4, 0), 0.2],
			"R hand": Vector3(-10, 0, 0), "R fingers": Vector2(8, -6), "L upper arm": Vector3(-3, 0, 5), "L hand": Vector3(0, 0, 8),
			"Eyes": [Vector3(4, 6, 0), 0.0]}],
		[1.25, {"R reach": [1.0, head, Vector3(-0.1, 0.06, -0.045), Vector3(-26, 10, -4)], "Head": Vector3(3, -9, 9),
			"R fingers": Vector2(20, 0), "face:Shy": 0.6}],
		[1.9, {"R reach": [0.0, head, Vector3(-0.1, 0.06, -0.045), Vector3(-26, 10, -4)], "R collarbone": Vector3.ZERO,
			"R hand": Vector3.ZERO, "R fingers": Vector2(6, 2), "Eyes": [Vector3(14, 0, 0), 0.0], "Head": [Vector3(6, -3, 5), 0.05]}],
		[2.55, {"Eyes": [Vector3(-3, 0, 0), 0.0], "Head": [Vector3(-3, 2, 3), 0.06], "Neck": Vector3(0, 0, 1),
			"Upper chest": Vector3(-2, 0, 0), "face:Shy": 0.0, "face:Flirty": 0.7}],
		[3.4, {"Eyes": Vector3.ZERO, "Head": Vector3.ZERO, "Neck": Vector3.ZERO, "Upper chest": Vector3.ZERO,
			"L upper arm": Vector3.ZERO, "L hand": Vector3.ZERO, "R fingers": Vector2.ZERO}],
		[4.1, {"Body": Vector3.ZERO, "Pelvis": Vector3.ZERO, "Waist": Vector3.ZERO, "Chest": Vector3.ZERO, "face:Flirty": 0.0}],
	]
	return [beats, 5.6, [0.3, 2.45, 4.6]]


## stand_giggle: a quick breath in, then a giggle that shakes her: her chest and shoulders bobbing
## forward in little bursts that die away, her head tipping forward and to the side with each and
## turning half away, her left hand coming up to her chest, her right hand loose, her hips
## rocking back against it; then she looks back at you, still smiling.
## Where her left hand goes on her chest in the giggle (from her upper chest, m) and its wrist (deg).
const GIGGLE_AT := Vector3(0.02, -0.03, 0.155)
const GIGGLE_WRIST := Vector3(0.85, 10, 0)   # (see "L wrist" at the top)
const GIGGLE_HAND := Vector3(-4, 0, 0)


func _giggle() -> Array:
	var chest := "CC_Base_Spine02"
	var beats := [
		[0.0, {"Upper chest": Vector3(-3, 0, 0), "Head": Vector3(-4, 0, 0), "L collarbone": Vector3(0, 0, 3),
			"R collarbone": Vector3(0, 0, -3), "face:Surprised": 0.25}],
		[0.3, {"face:Surprised": 0.0, "face:Laugh": 0.9, "L reach": [1.0, chest, GIGGLE_AT, Vector3(14, -6, 8)],
			"L hand": GIGGLE_HAND, "L wrist": GIGGLE_WRIST, "L fingers": Vector2(25, 4), "Eyes": [Vector3(6, -10, 0), 0.0],
			"Head": [Vector3(4, -14, -6), 0.04], "Neck": Vector3(2, -5, -2)}],
	]
	# The bursts: chest and shoulders forward, then back up, smaller each time.
	var t := 0.42
	var amp := 1.0
	for i in 5:
		beats.append([t, {"Chest": Vector3(5 * amp, -2 * amp, 0), "Upper chest": Vector3(4 * amp, 0, 0),
			"L collarbone": Vector3(0, 0, -4 * amp), "R collarbone": Vector3(0, 0, 4 * amp),
			"Pelvis": Vector3(-2 * amp, 0, 0), "Head": Vector3(6 + 5 * amp, -14, -6)}])
		beats.append([t + 0.13, {"Chest": Vector3(-1 * amp, 0, 0), "Upper chest": Vector3(-1.5 * amp, 0, 0),
			"L collarbone": Vector3(0, 0, 1 * amp), "R collarbone": Vector3(0, 0, -1 * amp),
			"Pelvis": Vector3(0.5 * amp, 0, 0), "Head": Vector3(2, -12, -5)}])
		t += 0.27 + 0.03 * i
		amp *= 0.72
	beats.append_array([
		[t + 0.1, {"Chest": Vector3.ZERO, "Upper chest": Vector3(-1.5, 0, 0), "L collarbone": Vector3.ZERO,
			"R collarbone": Vector3.ZERO, "Pelvis": Vector3.ZERO, "Eyes": [Vector3(0, 4, 0), 0.0],
			"Head": [Vector3(-1, 4, 3), 0.05], "Neck": Vector3.ZERO, "face:Laugh": 0.0, "face:Happy": 0.9}],
		[t + 0.6, {"L reach": [0.0, chest, GIGGLE_AT, Vector3(14, -6, 8)], "L hand": Vector3.ZERO, "L wrist": Vector3.ZERO,
			"L fingers": Vector2.ZERO, "Eyes": Vector3.ZERO}],
		[t + 1.3, {"Head": Vector3.ZERO, "Upper chest": Vector3.ZERO, "face:Happy": 0.35}],
		[t + 2.0, {"face:Happy": 0.0}],
	])
	return [beats, t + 2.6, [0.25, t + 0.15]]


## stand_hip_sway: as if to a song, her hips swinging side to side three times, her waist,
## chest and head each answering a little later the other way so the sway runs up her body,
## her arms swinging loosely out with it, her eyes half shut, a small smile.
func _hip_sway() -> Array:
	var beats := [[0.0, {"face:Flirty": 0.55, "face:Sleepy": 0.25}]]
	var t := 0.15
	for i in 6:
		var s := 1.0 if i % 2 == 0 else -1.0
		var a := 1.0 if i < 5 else 0.5
		beats.append([t, {"Body": Vector3(0.05 * s * a, 0, 0), "Pelvis": Vector3(0, 4 * s * a, -9 * s * a),
			"Waist": Vector3(0, -2 * s * a, 6 * s * a), "Chest": Vector3(0, -1.5 * s * a, 3.5 * s * a),
			"Upper chest": Vector3(0, 0, 1 * s * a), "Head": Vector3(0, 2 * s * a, -4 * s * a), "Neck": Vector3(0, 0, -1.5 * s * a),
			"L upper arm": Vector3(0, 0, (4 if s > 0 else -1) * a), "R upper arm": Vector3(0, 0, (1 if s > 0 else -4) * a),
			"L forearm": Vector3(-6 * a, 0, 0), "R forearm": Vector3(-6 * a, 0, 0),
			"L hand": Vector3(0, 0, 6 * s * a), "R hand": Vector3(0, 0, 6 * s * a)}])
		t += 0.62
	beats.append_array([
		[t, {"Body": Vector3.ZERO, "Pelvis": Vector3.ZERO, "Waist": Vector3.ZERO, "Chest": Vector3.ZERO,
			"Upper chest": Vector3.ZERO, "Head": Vector3.ZERO, "Neck": Vector3.ZERO, "L upper arm": Vector3.ZERO,
			"R upper arm": Vector3.ZERO, "L forearm": Vector3.ZERO, "R forearm": Vector3.ZERO, "L hand": Vector3.ZERO,
			"R hand": Vector3.ZERO, "face:Sleepy": 0.0, "face:Flirty": 0.3}],
		[t + 0.9, {"face:Flirty": 0.0}],
	])
	return [beats, t + 1.8, [0.9, t + 0.3]]


## stand_neck_roll: a stretch: her head tipping slowly over to her left, rolling forward and over
## to her right, her eyes shut, her shoulders following it round; then both shoulders rolled up,
## back and down, her chest lifting as she breathes in, and a relaxed breath out with a smile.
func _neck_roll() -> Array:
	var beats := [
		[0.0, {"face:Sleepy": 0.9, "Head": Vector3(2, 4, -13), "Neck": Vector3(0, 2, -7), "Upper neck": Vector3(0, 0, -5),
			"L collarbone": [Vector3(0, 0, -3), 0.3], "R collarbone": [Vector3(0, 0, -3), 0.3], "Chest": [Vector3(0, 0, -1.5), 0.3]}],
		[1.1, {"Head": Vector3(14, 0, -4), "Neck": Vector3(8, 0, -2), "Upper neck": Vector3(5, 0, -1),
			"L collarbone": Vector3(0, 0, 0), "R collarbone": Vector3(0, 0, 0), "Chest": Vector3(2, 0, 0)}],
		[1.8, {"Head": Vector3(4, -4, 13), "Neck": Vector3(1, -2, 7), "Upper neck": Vector3(0, 0, 5),
			"L collarbone": [Vector3(0, 0, 3), 0.3], "R collarbone": [Vector3(0, 0, 3), 0.3], "Chest": [Vector3(0, 0, 1.5), 0.3]}],
		[2.7, {"Head": Vector3(-6, 0, 2), "Neck": Vector3(-3, 0, 0), "Upper neck": Vector3(-2, 0, 0), "Chest": Vector3.ZERO,
			"L collarbone": Vector3(0, 0, 8), "R collarbone": Vector3(0, 0, -8), "Upper chest": Vector3(-2, 0, 0)}],
		[3.15, {"L collarbone": Vector3(0, 7, 4), "R collarbone": Vector3(0, -7, -4), "Upper chest": Vector3(-5, 0, 0),
			"Chest": Vector3(-2, 0, 0), "Head": Vector3(-3, 0, 0)}],
		[3.6, {"L collarbone": Vector3(0, 2, -3), "R collarbone": Vector3(0, -2, 3), "Upper chest": Vector3(-1, 0, 0),
			"Chest": Vector3.ZERO, "face:Sleepy": 0.0, "face:Happy": 0.6}],
		[4.3, {"L collarbone": Vector3.ZERO, "R collarbone": Vector3.ZERO, "Upper chest": Vector3(1.5, 0, 0),
			"Head": Vector3(1, 0, 0), "Neck": Vector3.ZERO, "Upper neck": Vector3.ZERO}],
		[5.0, {"Upper chest": Vector3.ZERO, "Head": Vector3.ZERO, "face:Happy": 0.0}],
	]
	return [beats, 6.0, [4.0]]
