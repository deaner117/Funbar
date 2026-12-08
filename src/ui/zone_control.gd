extends Node3D
## One row of speaker-zone controls: the zone's name, Vol - / a level bar / Vol + and Mute.
## Used on the speakers themselves, on the jukebox, on the games room's wall plate and in the
## menu's Music page. It only asks the jukebox (which holds the zones' state and syncs it) and
## shows what it says; jukebox.set_zone() refreshes every control.
##
## near > 0 makes it pop up only while your head is within that many metres (across the floor)
## of it, for speakers too small to carry their controls all the time.

const Kit := preload("res://src/core/kit.gd")
const Button3D := preload("res://src/ui/button3d.gd")

## The speaker zones. Each has a level (0..ZONE_MAX) and a mute, shared by everyone in the room.
const ZONES := ["Patio", "Yard", "Games Room", "Lounge"]
const ZONE_MAX := 10

var jb: Node
var zone := 0
var near := 0.0

var _name: Label3D
var _level: Label3D
var _fill: MeshInstance3D
var _mute: Button3D
var _bar_x := 0.0
var _bar_w := 0.1
var _name_color: Color


## width: the whole row, in metres; h: the buttons' height. show_name: the zone's name at the
## left (leave it off where a heading already says it).
func _init(jukebox: Node, z: int, width := 0.4, h := 0.042, show_name := true, name_color := Color(0.95, 0.85, 0.6)) -> void:
	jb = jukebox
	zone = z
	_name_color = name_color
	var name_w := width * 0.2 if show_name else 0.0
	var step_w := h * 1.15
	var mute_w := h * 2.3   # room for "Unmute" on one line at the button's text size
	var gap := 0.006
	_bar_w = width - name_w - step_w * 2.0 - mute_w - gap * 4.0
	var x := -width / 2.0
	if show_name:
		_name = Kit.add_label(self, ZONES[z], h * 0.5, Vector3(x + name_w / 2.0, 0, 0.004), 0.0, _name_color)
		_name.width = name_w / _name.pixel_size
		_name.autowrap_mode = TextServer.AUTOWRAP_WORD   # "Games / Room", never "Loun / ge"
		x += name_w + gap
	_button("-", Vector2(step_w, h), x + step_w / 2.0, Color(0.3, 0.3, 0.38), jb.step_zone.bind(z, -1))
	x += step_w + gap
	_bar_x = x
	var bg := MeshInstance3D.new()
	bg.mesh = Kit.box_mesh(Vector3(_bar_w, h * 0.7, 0.004))
	bg.material_override = Kit.flat(Color(0.05, 0.05, 0.07))
	bg.position = Vector3(x + _bar_w / 2.0, 0, 0)
	bg.layers = Kit.VIS_ALL
	add_child(bg)
	_fill = MeshInstance3D.new()
	_fill.mesh = Kit.box_mesh(Vector3(_bar_w, h * 0.5, 0.004))
	_fill.material_override = Kit.flat(Color(0.3, 0.8, 0.45))
	_fill.position = Vector3(x + _bar_w / 2.0, 0, 0.003)
	_fill.layers = Kit.VIS_ALL
	add_child(_fill)
	_level = Kit.add_label(self, "", h * 0.42, Vector3(x + _bar_w / 2.0, 0, 0.008))
	x += _bar_w + gap
	_button("+", Vector2(step_w, h), x + step_w / 2.0, Color(0.3, 0.3, 0.38), jb.step_zone.bind(z, 1))
	x += step_w + gap
	_mute = _button("Mute", Vector2(mute_w, h), x + mute_w / 2.0, Color(0.55, 0.22, 0.22), jb.toggle_zone_mute.bind(z))
	jb.zone_controls.append(self)


func _button(text: String, size: Vector2, x: float, color: Color, cb: Callable) -> Button3D:
	var b := Button3D.new(text, size, color, cb)
	b.position = Vector3(x, 0, 0)
	add_child(b)
	return b


func _ready() -> void:
	refresh()
	if near > 0.0:
		visible = false
	else:
		set_process(false)


func refresh() -> void:
	var level: int = jb.zone_level[zone]
	var muted: bool = jb.zone_muted[zone]
	var f := maxf(float(level) / ZONE_MAX, 0.001)
	_fill.scale.x = f
	_fill.position.x = _bar_x + _bar_w * f / 2.0
	_fill.material_override = Kit.flat(Color(0.35, 0.35, 0.38) if muted else Color(0.3, 0.8, 0.45))
	_level.text = "MUTED" if muted else ("OFF" if level == 0 else "%d" % level)
	_mute.set_text("Unmute" if muted else "Mute")
	_mute.active = muted
	if _name:
		_name.modulate = _name_color.lerp(Color(0.5, 0.5, 0.5), 0.5) if muted else _name_color


func _process(_delta: float) -> void:
	if near <= 0.0:
		return
	var ear: Variant = jb.ear()
	var d := INF
	if ear != null:
		var p := global_position
		d = Vector2(p.x, p.z).distance_to(Vector2((ear as Vector3).x, (ear as Vector3).z))
	var want := d < near
	if want != visible:
		visible = want
