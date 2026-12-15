extends StaticBody3D
## A flat slider for the menu: point a hand's laser at it and pull the trigger (or pinch), then
## keep holding and move the laser along it (hand.gd calls drag_to with where the laser meets
## it). on_change gets the new value, from 0 (left end) to 1 (right end). Like Button3D, its
## collider turns off while it's hidden.

const Kit := preload("res://src/core/kit.gd")

var on_change: Callable
var value := 0.0              # 0..1
var _w := 0.3
var _fill: MeshInstance3D
var _knob: MeshInstance3D
var _knob_mat: StandardMaterial3D
var _hover_frame := -100
var _hovered := false


func _init(width := 0.3, height := 0.04, callback := Callable()) -> void:
	collision_layer = Kit.LAYER_UI
	collision_mask = 0
	on_change = callback
	_w = width
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(width, height, 0.02)
	cs.shape = shape
	add_child(cs)
	# The track, the part of it up to the value, and the knob.
	var track := _bar(Vector3(width, 0.012, 0.006), Color(0.2, 0.22, 0.28), 0.0)
	track.position.z = -0.002
	_fill = _bar(Vector3(width, 0.012, 0.006), Color(0.35, 0.6, 0.95), 0.0)
	_knob = _bar(Vector3(0.014, height * 0.8, 0.012), Color(0.9, 0.92, 0.95), 0.004)
	_knob_mat = _knob.material_override
	set_value(0.0)


func _bar(size: Vector3, color: Color, z: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = Kit.box_mesh(size)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = color
	mi.material_override = m
	mi.layers = Kit.VIS_ALL
	mi.position.z = z
	add_child(mi)
	return mi


## Shows v (0..1) without calling on_change.
func set_value(v: float) -> void:
	value = clampf(v, 0.0, 1.0)
	_fill.scale.x = maxf(value, 0.001)
	_fill.position.x = -_w / 2.0 + _w * value / 2.0
	_knob.position.x = -_w / 2.0 + _w * value


## Called every physics frame a laser is on it.
func hover() -> void:
	_hover_frame = Engine.get_physics_frames()


## The trigger went down on it: the drag starts (hand.gd then calls drag_to).
func press() -> bool:
	return is_visible_in_tree()


## The laser, held on it, now meets its plane at world point p.
func drag_to(p: Vector3) -> void:
	var x := (global_transform.affine_inverse() * p).x
	set_value(x / _w + 0.5)
	hover()
	if on_change.is_valid():
		on_change.call(value)


func _notification(what: int) -> void:
	# Also on entering the tree: one added under a hidden parent (a page or pane that's hidden)
	# gets no visibility notice, and would block the lasers unseen.
	if what == NOTIFICATION_VISIBILITY_CHANGED or what == NOTIFICATION_ENTER_TREE:
		collision_layer = Kit.LAYER_UI if is_visible_in_tree() else 0


func _process(_delta: float) -> void:
	var h := Engine.get_physics_frames() - _hover_frame <= 2
	if h != _hovered:
		_hovered = h
		_knob_mat.albedo_color = Color(1.0, 0.85, 0.4) if h else Color(0.9, 0.92, 0.95)
