extends Node3D
## The secret room's guest: "Topless sexy girl with Heels" by patromes (Sketchfab, CC-BY 4.0, see
## CREDITS.md), a Character Creator model (102 bones, 1k textures) in models/npcobserver. She
## plays the model's own clip, a 22.5 s standing routine: she shifts her weight, turns side-on
## and looks back over her shoulder, holds her arms out and stretches them overhead, and wanders
## up to about 25 cm from her spot as she does. Each loop's end crossfades into the next one's
## start (it ends 6 cm and a few degrees off where it starts). Now and then she makes eye contact
## with a player in the room (guest_look.gd, over whatever she's doing). Local only: nothing is
## networked.
##
## She keeps everything she can move with: all 102 bones, her teeth and tongue, and her 807
## blend shapes (the facial expressions, named morph_<n> by the model's own numbering, so a
## shape has the same name on every mesh it moves; the model file lost only the 592 that moved
## nothing). Her clip moves only her bones (models/strip_import.gd drops its tracks that never
## change, which would otherwise pin her face and resting bones every frame), so code can set her
## blend shapes, or pose bones after the clip has run (_process), to animate her further.
##
## Cost: about 55,000 triangles in 21 draw calls (fewer far off: the meshes keep their LODs), so
## she's only drawn when she can be seen. room_cull.gd sorts her into the secret room, which is
## drawn only while the bookshelf is open and lines up with your head, or while you're in there
## or up the stair tower behind it; the Debug page's "Multiplayer" switch (the tub guests')
## hides her too. While she's hidden her clip stands still (no bone or skinning work at all)
## and goes on from there when she's next seen. Her hair, lashes and lace are cut out with
## alpha-to-coverage instead of blended with a depth pre-pass (one draw each, not two, and no
## sorting).

const Kit := preload("res://src/core/kit.gd")
const Outfit := preload("res://src/characters/guest_outfit.gd")
const Poser := preload("res://src/characters/guest_poser.gd")
const GuestAnim := preload("res://src/characters/guest_anim.gd")
const GuestFace := preload("res://src/characters/guest_face.gd")
const GuestMakeup := preload("res://src/characters/guest_makeup.gd")
const GuestLook := preload("res://src/characters/guest_look.gd")
## The big Tune panel her pose, face and animation controls are on (tune_panel.gd).
const PANEL := "Guest"
const SCENE := "res://models/npcobserver/character_model_1k.glb"
## Hair cards, lashes and the lace: cut out instead of blended.
const CUTOUT := ["Transparency", "Eyelash", "Underwear"]
## Thin blended overlays round the eyes (shadow and wetness): left blended, without the pre-pass.
const OVERLAY := ["Tearline", "Eye_Occlusion"]
## How long each loop's end blends into the next one's start (s).
const LOOP_BLEND := 0.8
## Her ponytail's material, and how far down it goes over from her head to her chest (m; _loose_tail).
const TAIL := "tail_Transparency"
const TAIL_FADE := 0.2
## The clip's two names (the same clip twice, so one can blend into the other).
const CLIPS := ["guest/a", "guest/b"]
## The secret room's ceiling (m): a head under it and in the room's floor plan is in the room.
const ROOM_TOP := 3.6

var main: Node
var _model: Node3D
var _ap: AnimationPlayer
var _probe: GeometryInstance3D   # her body: room_cull and the Debug page hide it with the rest
var _clip := 0
var _still := false
## Her shirt, skirt and glasses (guest_outfit.gd), skinned to her skeleton.
var outfit: Outfit
## Posing her by hand from her Tune panel, and saving key frames (guest_poser.gd).
var poser: Poser
## Playing sequences of key frames, moves and walks on her, to preview (guest_anim.gd).
var anim: GuestAnim
## Her face's expression shapes (guest_face.gd).
var face: GuestFace
## Her makeup (guest_makeup.gd): her head's shader and her lashes.
var makeup: GuestMakeup
## Her eye contact with the players in the room (guest_look.gd), after everything else.
var look: GuestLook
## A see-through thing she stands at (secret_room.gd sets them: the glass desk and its shape,
## secret_desk.gd's Shape). See-through things draw after the opaque ones, each by its
## render_priority, then from far to near by its middle; the desk's middle is far from hers, so
## it could draw under her see-through clothes and hair even where it's in front of them. So
## while it stands between you and her it draws after them (GLASS_FRONT), else before
## (GLASS_BACK: from inside the curve, it's behind her). Checked every GLASS_EVERY frames.
var glass: GeometryInstance3D
var glass_shape: Object
const GLASS_FRONT := Outfit.OVER_PRIORITY + 1
const GLASS_BACK := Outfit.INSIDE_PRIORITY - 1
const GLASS_EVERY := 4
var _glass_n := 0


## Stands her at pos (on the floor), turned by yaw (0: facing +z).
func setup(pos: Vector3, yaw: float) -> void:
	position = pos
	rotation.y = yaw
	var ps := load(SCENE) as PackedScene
	if ps == null:
		push_warning("Secret room guest model missing")
		return
	_model = ps.instantiate() as Node3D
	add_child(_model)
	_dress()
	makeup = GuestMakeup.new()
	makeup.main = main
	add_child(makeup)
	makeup.setup(_model)
	if _probe != null:
		Poser.weight_breasts(_probe)   # (before her shirt copies her body's weights)
	outfit = Outfit.new()
	outfit.main = main
	add_child(outfit)
	outfit.setup(_model.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D, _probe as MeshInstance3D,
		main == null or main.args.has("shots"))   # (screenshots and tests: dressed at once)
	makeup.add_rows()
	_ap = _model.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
	var clip := _ap.get_animation(_ap.get_animation_list()[0])
	clip.loop_mode = Animation.LOOP_NONE
	var lib := AnimationLibrary.new()
	lib.add_animation("a", clip)
	lib.add_animation("b", clip.duplicate())
	_ap.add_animation_library("guest", lib)
	# Advanced by hand in _process, only while she's seen.
	_ap.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	_ap.play(CLIPS[0])
	_ap.seek(0.0, true)   # (posed from the start, never in her T-pose)
	# Screenshots catch her standing still at the clip's start, as with the culling on or off.
	_still = main != null and main.args.has("shots")
	var sk := _model.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	poser = Poser.new()
	add_child(poser)
	face = GuestFace.new()
	add_child(face)
	anim = GuestAnim.new()
	add_child(anim)
	poser.anim = anim
	poser.face = face
	face.on_change = poser.face_changed
	face.poser = poser
	# Their controls go on a big Tune panel of her own (opened from the menu's Tune page).
	var tune: Node = main.get("tune") if main != null else null
	if tune != null:
		for t: Node in [poser, face, anim]:
			tune.use_panel(t, PANEL)
		tune.add_action("Secret room guest", "Pose, face and animation", main, "toggle_tune_panel",
			[PANEL, "Secret room guest: pose, face and animation"], "Her controls", true)
	poser.setup(sk, _ap, main)
	face.setup(_model, main)
	anim.setup(self, sk, clip, _ap.get_node(_ap.root_node), poser, main)
	# Eye contact: added after the poser's gravity, so it runs last.
	look = GuestLook.new()
	look.name = "Look"
	look.body = self
	look.people = _people_in_room
	look.active = false
	sk.add_child(look)
	look.setup(poser._find)
	if tune != null:
		tune.use_panel(look, PANEL)
		tune.add_choice(Poser.SECTION, "Eye contact (now and then)", look, "eye_contact",
			PackedStringArray(["Off", "On"]), true)
	# Baked animations (guest_anim.bake): the project's, then this headset's own.
	for dir: String in [GuestAnim.BAKED_RES, GuestAnim.BAKED_TO]:
		if DirAccess.dir_exists_absolute(dir):
			for f: String in DirAccess.get_files_at(dir):
				if f.ends_with(".res") or f.ends_with(".tres"):
					var a := load(dir.path_join(f)) as Animation
					if a != null:
						anim.add_baked(f.get_basename(), a)


## Her model (the Debug page's "Secret guest" switch hides it).
func visual() -> Node3D:
	return _model


func _dress() -> void:
	for mi: MeshInstance3D in _model.find_children("*", "MeshInstance3D", true, false):
		mi.layers = Kit.VIS_SECRET   # lit by the secret room's lamp only
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var src := mi.mesh.surface_get_material(0) as BaseMaterial3D
		if src == null:
			continue
		var mname := src.resource_name
		if mname == "Std_Skin_Body":
			_probe = mi
		if mname == TAIL:
			_loose_tail(mi)
		var m := src.duplicate() as BaseMaterial3D
		if _matches(mname, CUTOUT):
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
			m.alpha_scissor_threshold = 0.4
			m.alpha_antialiasing_mode = BaseMaterial3D.ALPHA_ANTIALIASING_ALPHA_TO_COVERAGE
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
			# (Alpha to coverage draws them with the see-through things: the lace before her
			# outfit, which goes over it, and her hair and lashes after, over the outfit.)
			m.render_priority = Outfit.UNDER_PRIORITY if mname.contains("Underwear") else Outfit.OVER_PRIORITY
		elif _matches(mname, OVERLAY):
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		else:
			# Closed and opaque: no need to draw their insides.
			m.cull_mode = BaseMaterial3D.CULL_BACK
		mi.set_surface_override_material(0, m)


## Her ponytail comes all on her head bone, rigid: as she bent forward with her head up, or
## lifted her chin, its lower end swung into her back. Once, as she's made: from just under her
## skull down (TAIL_FADE m) it goes over to her upper chest's bone, so it lies down her back
## and goes with it (no per-frame cost; her clips, key frames and baked moves are bones only).
func _loose_tail(mi: MeshInstance3D) -> void:
	var skin := mi.skin
	var sk := mi.get_node_or_null(mi.skeleton) as Skeleton3D
	if skin == null or sk == null or mi.mesh.get_blend_shape_count() > 0:
		return
	var head := -1
	var chest := -1
	for i in skin.get_bind_count():
		var b := skin.get_bind_bone(i)
		var bname := sk.get_bone_name(b) if b >= 0 else String(skin.get_bind_name(i))
		if bname.begins_with("CC_Base_Head"):
			head = i
		elif bname.begins_with("CC_Base_Spine02"):
			chest = i
	if head < 0 or chest < 0:
		return
	# Where her head's joint is in the mesh's own space, as bound.
	var top := skin.get_bind_pose(head).affine_inverse().origin.y - 0.02
	var arr := mi.mesh.surface_get_arrays(0)
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var bones: PackedInt32Array = arr[Mesh.ARRAY_BONES]
	var wts: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
	var per := bones.size() / v.size()
	for i in v.size():
		var t := smoothstep(top, top - TAIL_FADE, v[i].y)
		for k in per:
			bones[i * per + k] = head if k == 0 else (chest if k == 1 else 0)
			wts[i * per + k] = (1.0 - t) if k == 0 else (t if k == 1 else 0.0)
	arr[Mesh.ARRAY_BONES] = bones
	arr[Mesh.ARRAY_WEIGHTS] = wts
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {},
		Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS if per == 8 else 0)
	mesh.surface_set_material(0, mi.mesh.surface_get_material(0))
	mi.mesh = mesh


static func _matches(mname: String, keys: Array) -> bool:
	for k: String in keys:
		if mname.contains(k):
			return true
	return false


## Whether she's drawn now: room_cull puts her body on no layers when the secret room can't be
## seen, and the Debug switch pushes her out of view range.
func _shown() -> bool:
	if _probe == null or _probe.layers == 0:
		return false
	return main == null or main.debug == null or bool(main.debug.on.get("guests", true))


func _process(delta: float) -> void:
	if poser != null:
		poser.seen(_shown())   # (her breasts' gravity only while she's seen)
	if glass != null:
		_order_glass()
	if look != null:
		look.active = _shown() and not _still and not (poser != null and poser.paused)
	if _ap == null or _still or (poser != null and poser.paused) or not _shown():
		return
	if face != null:
		face.before_clip()
	_ap.advance(delta)
	var round_end := _ap.current_animation_position >= _ap.current_animation_length - LOOP_BLEND
	if face != null:
		face.after_clip(delta)
	if round_end:
		# Round to its end: now and then a fidget there (guest_anim pauses her clip for it and
		# comes back to this pose); else, or once back, her clip again from its start.
		if anim != null and str(_ap.current_animation) in CLIPS and anim.clip_ended():
			return
		_clip = 1 - _clip
		_ap.play(CLIPS[_clip], LOOP_BLEND)


## The players whose heads are in the secret room ([key, head position (world)]; "me" for this
## headset's): who she can look at (guest_look.gd).
func _people_in_room() -> Array:
	var out := []
	if main == null or main.get("mansion") == null:
		return out
	var room: Rect2 = main.mansion.rooms.get("Secret Room", Rect2())
	if main.camera != null and _in(room, main.camera.global_position):
		out.append(["me", main.camera.global_position])
	for s: int in main.avatars:
		var h: Vector3 = main.avatars[s].head_position()
		if _in(room, h):
			out.append([s, h])
	return out


static func _in(room: Rect2, p: Vector3) -> bool:
	return p.y < ROOM_TOP and room.has_point(Vector2(p.x, p.z))


## The glass's draw order (see glass): after her see-through things while it's between your eyes
## and her, before them otherwise.
func _order_glass() -> void:
	_glass_n -= 1
	if _glass_n > 0 or main == null or main.camera == null or not _shown():
		return
	_glass_n = GLASS_EVERY
	var mat := glass.material_override
	var p := GLASS_FRONT if glass_shape.between(main.camera.global_position, global_position) else GLASS_BACK
	if mat != null and mat.render_priority != p:
		mat.render_priority = p
