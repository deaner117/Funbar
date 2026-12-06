extends Node3D
## The Detect Test's debug panel: the camera preview (with boxes drawn on it), a text readout
## and eight buttons you press by touching them with a fingertip or a controller's tip (keys
## 1-8 on the desktop). Its front is +Z.

signal pressed(id: String)

const Kit := preload("res://kit.gd")
const SIZE := Vector2(0.62, 0.44)
const PREVIEW := Vector2(0.30, 0.225)
const BTN := Vector2(0.13, 0.042)
const BUTTONS := ["cam", "view", "crop", "side", "pose", "force", "rate", "center"]

var _preview_mat: StandardMaterial3D
var _tex: ImageTexture
var _info: Label3D
var _buttons := {}     # id -> {"pos": Vector2, "label": Label3D, "mesh": MeshInstance3D, "hot": bool}
var _touching := {}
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
	for i in BUTTONS.size():
		var col := i % 4
		var row := i / 4
		var pos := Vector2(-SIZE.x / 2.0 + 0.02 + BTN.x / 2.0 + col * (BTN.x + 0.015),
			-SIZE.y / 2.0 + 0.025 + BTN.y / 2.0 + (1 - row) * (BTN.y + 0.015))
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(BTN.x, BTN.y, 0.01)
		mi.mesh = bm
		mi.material_override = _btn_mat
		mi.position = Vector3(pos.x, pos.y, 0.007)
		add_child(mi)
		var l := Kit.label(BUTTONS[i], 0.012, Color.WHITE)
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


## Presses a button when one of `points` (world space) first touches it.
func poke(points: Array, delta: float) -> void:
	var inv := global_transform.affine_inverse()
	for id: String in _buttons:
		var b: Dictionary = _buttons[id]
		_cooldown[id] = maxf(0.0, float(_cooldown.get(id, 0.0)) - delta)
		var c: Vector2 = b["pos"]
		var touching := false
		for p: Vector3 in points:
			var l := inv * p
			if absf(l.x - c.x) < BTN.x / 2.0 and absf(l.y - c.y) < BTN.y / 2.0 and l.z < 0.03 and l.z > -0.04:
				touching = true
				break
		if touching and not bool(_touching.get(id, false)) and float(_cooldown[id]) <= 0.0:
			_cooldown[id] = 0.4
			pressed.emit(id)
		_touching[id] = touching
		if touching != bool(b["hot"]):
			b["hot"] = touching
			(b["mesh"] as MeshInstance3D).material_override = _btn_hot if touching else _btn_mat
