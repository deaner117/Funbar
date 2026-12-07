extends RefCounted
## Stand-in models for real things held in the hand (real_drinks.gd in the mansion, and the
## Detect Test): a beer can, a phone, a cup and a glass. Simple shapes at real sizes, each centred
## on its middle:
## - can, cup and glass: their axis is +Y (top up);
## - phone: long side +Y, screen facing +Z.
## Faces are kept 2+ mm apart (no z-fighting, see CLAUDE.md).

const KINDS := ["can", "phone", "cup", "glass"]

const CAN_R := 0.033      # 355 ml can: 66 mm across, 123 mm tall
const CAN_H := 0.123
const PHONE := Vector3(0.072, 0.150, 0.008)
const CUP_TOP_R := 0.045
const CUP_BOTTOM_R := 0.032
const CUP_H := 0.11
const GLASS_TOP_R := 0.041   # a pint glass: 82 mm across the top, 150 mm tall
const GLASS_BOTTOM_R := 0.031
const GLASS_H := 0.15


static func make(kind: String, layers := 1) -> Node3D:
	var n := _make(kind)
	if n and layers != 1:
		for c: Node in n.get_children():
			if c is VisualInstance3D:
				(c as VisualInstance3D).layers = layers
	return n


static func _make(kind: String) -> Node3D:
	match kind:
		"can":
			return _can()
		"phone":
			return _phone()
		"cup":
			return _cup()
		"glass":
			return _glass()
	return null


static func _mat(c: Color, rough := 0.6) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	return m


static func _flat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return m


static func _cyl(parent: Node3D, r_bottom: float, r_top: float, h: float, y: float, m: Material) -> MeshInstance3D:
	var cm := CylinderMesh.new()
	cm.bottom_radius = r_bottom
	cm.top_radius = r_top
	cm.height = h
	cm.radial_segments = 24
	cm.rings = 1
	var mi := MeshInstance3D.new()
	mi.mesh = cm
	mi.material_override = m
	mi.position = Vector3(0, y, 0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


static func _box(parent: Node3D, size: Vector3, pos: Vector3, m: Material) -> MeshInstance3D:
	var bm := BoxMesh.new()
	bm.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = bm
	mi.material_override = m
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


## Aluminium can with a blue label band and a darker lid.
static func _can() -> Node3D:
	var n := Node3D.new()
	n.name = "Can"
	_cyl(n, CAN_R, CAN_R, CAN_H, 0.0, _mat(Color(0.78, 0.8, 0.82), 0.35))
	_cyl(n, CAN_R + 0.0022, CAN_R + 0.0022, 0.06, -0.005, _mat(Color(0.12, 0.32, 0.75)))
	_cyl(n, 0.027, 0.027, 0.006, CAN_H / 2.0, _mat(Color(0.55, 0.57, 0.6), 0.4))
	return n


## Black phone with a lit screen on +Z.
static func _phone() -> Node3D:
	var n := Node3D.new()
	n.name = "Phone"
	_box(n, PHONE, Vector3.ZERO, _mat(Color(0.08, 0.08, 0.09), 0.4))
	_box(n, Vector3(PHONE.x - 0.006, PHONE.y - 0.01, 0.006), Vector3(0, 0, 0.003), _flat(Color(0.25, 0.55, 0.95)))
	_box(n, Vector3(0.02, 0.02, 0.006), Vector3(-0.018, 0.055, -0.003), _mat(Color(0.2, 0.2, 0.22)))   # camera bump
	return n


## Red party cup with a dark inside showing at the top.
static func _cup() -> Node3D:
	var n := Node3D.new()
	n.name = "Cup"
	_cyl(n, CUP_BOTTOM_R, CUP_TOP_R, CUP_H, 0.0, _mat(Color(0.82, 0.1, 0.1)))
	_cyl(n, 0.041, 0.041, 0.004, CUP_H / 2.0 + 0.0005, _mat(Color(0.25, 0.04, 0.04)))
	return n


## A clear pint glass, two-thirds full of beer: the glass a see-through shell, the beer an
## opaque cylinder inside it (4 mm in from the walls) with a foam top.
static func _glass() -> Node3D:
	var n := Node3D.new()
	n.name = "Glass"
	var beer_h := GLASS_H * 0.66
	var beer_y := -GLASS_H / 2.0 + 0.006 + beer_h / 2.0
	var r_at := func(y: float) -> float:   # the glass's inner radius at height y (from its middle)
		return lerpf(GLASS_BOTTOM_R, GLASS_TOP_R, (y + GLASS_H / 2.0) / GLASS_H) - 0.004
	_cyl(n, r_at.call(beer_y - beer_h / 2.0), r_at.call(beer_y + beer_h / 2.0), beer_h, beer_y, _mat(Color(0.85, 0.55, 0.12), 0.3))
	_cyl(n, r_at.call(beer_y + beer_h / 2.0), r_at.call(beer_y + beer_h / 2.0 + 0.012), 0.012, beer_y + beer_h / 2.0 + 0.006, _mat(Color(0.95, 0.92, 0.85), 0.8))
	var gm := _mat(Color(0.8, 0.9, 1.0, 0.25), 0.1)
	gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gm.cull_mode = BaseMaterial3D.CULL_DISABLED
	var shell := _cyl(n, GLASS_BOTTOM_R, GLASS_TOP_R, GLASS_H, 0.0, gm)
	(shell.mesh as CylinderMesh).cap_top = false
	return n
