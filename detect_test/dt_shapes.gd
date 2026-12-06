extends RefCounted
## The Detect Test's stand-in models for real things held in the hand: a beer can, a phone and
## a cup. Simple shapes at real sizes, each centred on its middle:
## - can and cup: their axis is +Y (top up);
## - phone: long side +Y, screen facing +Z.
## Faces are kept 2+ mm apart (no z-fighting, see CLAUDE.md).

const KINDS := ["can", "phone", "cup"]

const CAN_R := 0.033      # 355 ml can: 66 mm across, 123 mm tall
const CAN_H := 0.123
const PHONE := Vector3(0.072, 0.150, 0.008)
const CUP_TOP_R := 0.045
const CUP_BOTTOM_R := 0.032
const CUP_H := 0.11


static func make(kind: String) -> Node3D:
	match kind:
		"can":
			return _can()
		"phone":
			return _phone()
		"cup":
			return _cup()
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
