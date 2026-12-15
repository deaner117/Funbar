extends StaticBody3D
## A flat button the hand lasers can point at and press with the trigger. Its collider turns off
## while it (or a parent) is hidden, so hidden menu pages can't be pressed.

const Kit := preload("res://src/core/kit.gd")

var on_press: Callable
var base_color: Color
## Drawn lit up, e.g. the selected choice in a row of options.
var active := false:
	set(v):
		active = v
		_refresh()
var enabled := true:
	set(v):
		enabled = v
		_refresh()

var _mat: StandardMaterial3D
var _label: Label3D
var _hover_frame := -100
var _hovered := false
var _flash := 0.0


## text_h: the text's height (0: half the button's, up to 4 cm).
func _init(text := "", size := Vector2(0.12, 0.06), color := Color(0.22, 0.27, 0.36), callback := Callable(), text_h := 0.0) -> void:
	collision_layer = Kit.LAYER_UI
	collision_mask = 0
	on_press = callback
	base_color = color
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(size.x, size.y, 0.02)
	cs.shape = shape
	add_child(cs)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(size.x, size.y, 0.012)
	mi.mesh = bm
	mi.layers = Kit.VIS_ALL
	_mat = StandardMaterial3D.new()
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mi.material_override = _mat
	add_child(mi)
	_label = Kit.label(text, text_h if text_h > 0.0 else minf(size.y * 0.5, 0.04))
	_label.position.z = 0.008
	_label.width = size.x / _label.pixel_size
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_label)
	_refresh()


func set_text(t: String) -> void:
	_label.text = t


func get_text() -> String:
	return _label.text


## Called every physics frame a laser is on it.
func hover() -> void:
	_hover_frame = Engine.get_physics_frames()
	set_process(true)


func press() -> bool:
	if not enabled or not is_visible_in_tree():
		return false
	_flash = 0.12
	set_process(true)
	_refresh()
	if on_press.is_valid():
		on_press.call()
	return true


func _notification(what: int) -> void:
	# Also on entering the tree: one added under a hidden parent (a page or pane that's hidden)
	# gets no visibility notice, and would block the lasers unseen.
	if what == NOTIFICATION_VISIBILITY_CHANGED or what == NOTIFICATION_ENTER_TREE:
		collision_layer = Kit.LAYER_UI if is_visible_in_tree() else 0


## Idle buttons (hundreds of them) don't process: hover() and press() wake one up, and it goes
## back to sleep once the laser has left and the press's flash is over.
func _ready() -> void:
	set_process(false)


func _process(delta: float) -> void:
	var h := Engine.get_physics_frames() - _hover_frame <= 2
	if h != _hovered or _flash > 0.0:
		_hovered = h
		_flash = maxf(_flash - delta, 0.0)
		_refresh()
	if not _hovered and _flash <= 0.0:
		set_process(false)


func _refresh() -> void:
	if _mat == null:
		return
	var c := base_color
	if active:
		c = c.lightened(0.45)
	if _hovered:
		c = c.lightened(0.25)
	if not enabled:
		c = c.darkened(0.55)
	if _flash > 0.0:
		c = Color(1, 1, 1)
	_mat.albedo_color = c
	if _label:
		_label.modulate = Color(0.1, 0.1, 0.12) if (_flash > 0.0 or c.get_luminance() > 0.6) else Color.WHITE
