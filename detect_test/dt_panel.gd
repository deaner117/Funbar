extends Node3D
## The Detect Test's debug panel: the camera preview (with boxes drawn on it), a text readout
## and buttons you press by touching them with a fingertip or a controller's tip (keys 1-9 and 0
## on the desktop press the first ten). Its front is +Z.
##
## A press counts only when a fingertip comes at a button from the front. A finger already
## behind the panel's face (it was moved onto your hand by Recenter, or you slid along it
## sideways) presses nothing until it backs out.

## pointer: which entry of poke()'s points pressed (0 left hand, 1 right), -1 from a key.
signal pressed(id: String, pointer: int)

const Kit := preload("res://src/core/kit.gd")
const SIZE := Vector2(0.64, 0.49)
const PREVIEW := Vector2(0.30, 0.225)
const BTN := Vector2(0.108, 0.042)
const COLS := 5
const BUTTONS := ["cam", "view", "crop", "side", "pose",
	"force", "rate", "gpu", "center", "forget",
	"t_can", "t_cup", "t_glass", "t_none", "match"]
const FRONT := 0.03     # a fingertip nearer the face than this touches
const BACK := -0.04     # ...down to this far behind it

var _preview_mat: StandardMaterial3D
var _tex: ImageTexture
var _info: Label3D
var _buttons := {}     # id -> {"pos": Vector2, "label": Label3D, "mesh": MeshInstance3D, "hot": bool}
var _prev: Array = []  # each pointer's world position last frame (null: none)
var _cooldown := {}
var _btn_mat: StandardMaterial3D
var _btn_hot: StandardMaterial3D


func _ready() -> void:
	var board := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = SIZE
	board.mesh = q
	board.material_override = Kit.flat(Color(0.06, 0.07, 0.09))
	add_child(board)

	var preview := MeshInstance3D.new()
	var pq := QuadMesh.new()
	pq.size = PREVIEW
	preview.mesh = pq
	_preview_mat = StandardMaterial3D.new()
	_preview_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_preview_mat.albedo_color = Color(0.25, 0.25, 0.25)
	preview.material_override = _preview_mat
	preview.position = Vector3(-SIZE.x / 2.0 + 0.02 + PREVIEW.x / 2.0, SIZE.y / 2.0 - 0.02 - PREVIEW.y / 2.0, 0.003)
	add_child(preview)

	_info = Kit.label("", 0.0095, Color(0.9, 0.95, 1.0))
	_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_info.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_info.position = Vector3(-SIZE.x / 2.0 + 0.02 + PREVIEW.x + 0.015, SIZE.y / 2.0 - 0.02, 0.003)
	add_child(_info)

	_btn_mat = Kit.flat(Color(0.18, 0.22, 0.3))
	_btn_hot = Kit.flat(Color(0.3, 0.55, 0.95))
	var rows := ceili(BUTTONS.size() / float(COLS))
	for i in BUTTONS.size():
		var col := i % COLS
		var row := i / COLS
		var pos := Vector2(-SIZE.x / 2.0 + 0.02 + BTN.x / 2.0 + col * (BTN.x + 0.012),
			-SIZE.y / 2.0 + 0.02 + BTN.y / 2.0 + (rows - 1 - row) * (BTN.y + 0.012))
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(BTN.x, BTN.y, 0.01)
		mi.mesh = bm
		mi.material_override = _btn_mat
		mi.position = Vector3(pos.x, pos.y, 0.007)
		add_child(mi)
		var l := Kit.label(BUTTONS[i], 0.011, Color.WHITE)
		l.position = Vector3(pos.x, pos.y, 0.0145)
		add_child(l)
		_buttons[BUTTONS[i]] = {"pos": pos, "label": l, "mesh": mi, "hot": false}


func set_label(id: String, text: String) -> void:
	if _buttons.has(id):
		(_buttons[id]["label"] as Label3D).text = text


func set_info(text: String) -> void:
	_info.text = text


func show_preview(img: Image) -> void:
	if _tex == null or _tex.get_width() != img.get_width() or _tex.get_height() != img.get_height():
		_tex = ImageTexture.create_from_image(img)
		_preview_mat.albedo_texture = _tex
		_preview_mat.albedo_color = Color.WHITE
	else:
		_tex.update(img)


## The button under a point in the panel's space, or "".
func _button_at(l: Vector3) -> String:
	for id: String in _buttons:
		var c: Vector2 = _buttons[id]["pos"]
		if absf(l.x - c.x) < BTN.x / 2.0 and absf(l.y - c.y) < BTN.y / 2.0:
			return id
	return ""


## points: each pointer's world position, or null where there's none (a fixed order: left hand,
## right hand). Presses a button when a pointer crosses its face from the front this frame,
## both positions taken in the panel's current place.
func poke(points: Array, delta: float) -> void:
	var inv := global_transform.affine_inverse()
	for id: String in _buttons:
		_cooldown[id] = maxf(0.0, float(_cooldown.get(id, 0.0)) - delta)
	_prev.resize(points.size())
	var hot := {}
	for i in points.size():
		var p: Variant = points[i]
		if p == null:
			_prev[i] = null
			continue
		var l: Vector3 = inv * (p as Vector3)
		var id := _button_at(l)
		var inside := l.z < FRONT and l.z > BACK
		if id != "" and inside:
			hot[id] = true
			var was: Variant = _prev[i]
			var came_from_front := was != null and (inv * (was as Vector3)).z >= FRONT
			if came_from_front and float(_cooldown[id]) <= 0.0:
				_cooldown[id] = 0.4
				pressed.emit(id, i)
		_prev[i] = p
	for id: String in _buttons:
		var b: Dictionary = _buttons[id]
		var on := hot.has(id)
		if on != bool(b["hot"]):
			b["hot"] = on
			(b["mesh"] as MeshInstance3D).material_override = _btn_hot if on else _btn_mat
