extends Node3D
## The secret room's guest: "Topless sexy girl with Heels" by patromes (Sketchfab, CC-BY 4.0, see
## CREDITS.md), a Character Creator model (102 bones, 1k textures) in models/npcobserver. She
## plays the model's own clip, a 22.5 s standing routine: she shifts her weight, turns side-on
## and looks back over her shoulder, holds her arms out and stretches them overhead, and wanders
## up to about 25 cm from her spot as she does. Each loop's end crossfades into the next one's
## start (it ends 6 cm and a few degrees off where it starts). Local only: nothing is networked.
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
const SCENE := "res://models/npcobserver/character_model_1k.glb"
## Hair cards, lashes and the lace: cut out instead of blended.
const CUTOUT := ["Transparency", "Eyelash", "Underwear"]
## Thin blended overlays round the eyes (shadow and wetness): left blended, without the pre-pass.
const OVERLAY := ["Tearline", "Eye_Occlusion"]
## How long each loop's end blends into the next one's start (s).
const LOOP_BLEND := 0.8
## The clip's two names (the same clip twice, so one can blend into the other).
const CLIPS := ["guest/a", "guest/b"]
## What she wanders over as she poses (m, in her own frame, measured from the clip): the
## blocker that keeps you from walking through her covers it.
const BLOCK_CENTRE := Vector2(-0.1, 0.02)
const BLOCK_R := 0.38

var main: Node
var _model: Node3D
var _ap: AnimationPlayer
var _probe: GeometryInstance3D   # her body: room_cull and the Debug page hide it with the rest
var _clip := 0
var _still := false
## Her skirt, jacket and glasses (guest_outfit.gd), skinned to her skeleton.
var outfit: Outfit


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
	outfit = Outfit.new()
	outfit.main = main
	add_child(outfit)
	outfit.setup(_model.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D, _probe as MeshInstance3D,
		main == null or main.args.has("shots"))   # (screenshots and tests: dressed at once)
	_ap = _model.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
	var anim := _ap.get_animation(_ap.get_animation_list()[0])
	anim.loop_mode = Animation.LOOP_NONE
	var lib := AnimationLibrary.new()
	lib.add_animation("a", anim)
	lib.add_animation("b", anim.duplicate())
	_ap.add_animation_library("guest", lib)
	# Advanced by hand in _process, only while she's seen.
	_ap.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	_ap.play(CLIPS[0])
	_ap.seek(0.0, true)   # (posed from the start, never in her T-pose)
	# Screenshots catch her standing still at the clip's start, as with the culling on or off.
	_still = main != null and main.args.has("shots")
	_blocker()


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


static func _matches(mname: String, keys: Array) -> bool:
	for k: String in keys:
		if mname.contains(k):
			return true
	return false


## An invisible post round where she stands, so nobody walks through her.
func _blocker() -> void:
	var body := StaticBody3D.new()
	body.collision_layer = Kit.LAYER_BLOCKER
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = BLOCK_R
	cyl.height = 1.8
	cs.shape = cyl
	cs.position = Vector3(BLOCK_CENTRE.x, 0.9, BLOCK_CENTRE.y)
	body.add_child(cs)
	add_child(body)


## Whether she's drawn now: room_cull puts her body on no layers when the secret room can't be
## seen, and the Debug switch pushes her out of view range.
func _shown() -> bool:
	if _probe == null or _probe.layers == 0:
		return false
	return main == null or main.debug == null or bool(main.debug.on.get("guests", true))


func _process(delta: float) -> void:
	if _ap == null or _still or not _shown():
		return
	_ap.advance(delta)
	if _ap.current_animation_position >= _ap.current_animation_length - LOOP_BLEND:
		_clip = 1 - _clip
		_ap.play(CLIPS[_clip], LOOP_BLEND)
