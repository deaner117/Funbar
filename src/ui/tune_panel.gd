extends Node3D
## A big Tune panel of its own: the rows a script sends to it (tune.use_panel(self, name)) in three
## columns, each section's name over its rows, the columns as long as it takes to show them all
## (SHOWN rows at least: the panel grows taller), so nothing scrolls; rows added after it's made
## scroll a column at a time by the bar at the right. Opened and shut with
## main.toggle_tune_panel(name) (say from a button on the menu's Tune page), in front of you; the
## bar under it moves it (grab it, as the menu's), X shuts it. Made the first time it's opened,
## so it costs nothing until then; shut, it's hidden (nothing drawn, its buttons off).

const Kit := preload("res://src/core/kit.gd")
const Button3D := preload("res://src/ui/button3d.gd")
const TuneList := preload("res://src/ui/tune_list.gd")
const Menu := preload("res://src/ui/menu.gd")

const COLS := 3
const SHOWN := 25        # rows a column shows, at least
const MOST := 40         # and at most (taller, it would leave your view)
const CW := 0.7
const GAP := 0.05
const STEP := 0.058
const MARGIN := 0.03
const TITLE_H := 0.08
const INFO_H := 0.07
const GRIP_W := 0.4

var main: Node
## Which rows it shows (tune.use_panel's name).
var panel := ""
var title := ""
var list: TuneList
var _w := 0.0
var _h := 0.0
var _since := 0.0
var _shown := SHOWN


func _ready() -> void:
	_shown = _fit_shown()
	_w = MARGIN * 2.0 + COLS * CW + (COLS - 1) * GAP + 0.055
	_h = TITLE_H + (_shown - 1) * STEP + TuneList.ROW_H + INFO_H + 0.02
	var bg := MeshInstance3D.new()
	bg.mesh = Kit.box_mesh(Vector3(_w, _h, 0.01))
	# Opaque, so it's drawn before (behind) the alpha-blended text rather than over it.
	bg.material_override = Kit.flat(Color(0.07, 0.08, 0.11))
	bg.position.z = -0.012
	bg.layers = Kit.VIS_ALL
	add_child(bg)
	# The bar to move it by, by hand or with the laser (menu.gd's Grip).
	var grip := Menu.Grip.new(self, GRIP_W, Color(0.55, 0.58, 0.66))
	grip.mesh = Kit.rbox_mesh(Vector3(GRIP_W, 0.024, 0.016), 0.008)
	grip.position = Vector3(0, -_h / 2 - 0.035, 0)
	grip.layers = Kit.VIS_ALL
	add_child(grip)
	var t := Kit.add_label(self, title if title != "" else panel, 0.032, Vector3(-_w / 2 + MARGIN, _h / 2 - 0.04, 0), 0.0, Color(0.95, 0.8, 0.45))
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	var x := Button3D.new("X", Vector2(0.06, 0.05), Color(0.62, 0.22, 0.22), close)
	x.position = Vector3(_w / 2 - 0.045, _h / 2 - 0.04, 0)
	add_child(x)
	list = TuneList.new()
	list.main = main
	list.panel = panel
	list.cols = COLS
	list.shown = _shown
	list.cw = CW
	list.gap = GAP
	list.step = STEP
	list.headers = true
	list.position = Vector3(-_w / 2 + MARGIN, _h / 2 - TITLE_H - TuneList.ROW_H / 2.0, 0)
	add_child(list)
	list.build()
	list.info.position = Vector3(0, -_h / 2 + INFO_H / 2.0, 0) - list.position
	list.info.width = (_w - 0.08) / list.info.pixel_size
	list.info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	list.refresh()


## The rows a column needs for all of them to show at once in COLS columns, laid out as TuneList
## lays them (a section's name over its rows; a section that would start in a column's last
## three lines starts the next column instead).
func _fit_shown() -> int:
	var tune: Node = main.get("tune") if main != null else null
	if tune == null:
		return SHOWN
	var rows: Array = tune.rows(panel)
	for s in range(SHOWN, MOST + 1):
		var lines := 0
		var section := ""
		for r: Dictionary in rows:
			if r.section != section:
				section = r.section
				var at := lines % s
				if at > 0 and at >= s - 3:
					lines += s - at
				lines += 1
			lines += 1
		if lines <= s * COLS:
			return s
	return MOST


## Opens it in front of the head, a little further off than the menu (it's bigger).
func open_at(head: Transform3D) -> void:
	var f := -head.basis.z
	f.y = 0
	if f.length_squared() < 0.001:
		f = Vector3.FORWARD
	f = f.normalized()
	global_transform = Transform3D(Basis.looking_at(f, Vector3.UP), head.origin + f * 1.35 + Vector3(0, -0.15, 0))
	rotate_object_local(Vector3.RIGHT, -0.15)
	visible = true
	if list != null:
		list.refresh()


func close() -> void:
	visible = false


func _process(delta: float) -> void:
	# Kept up to date a few times a second while open: rows added or renamed, and numbers the
	# scripts change themselves.
	if not visible or list == null:
		return
	_since += delta
	if _since >= 0.2:
		_since = 0.0
		list.refresh()
