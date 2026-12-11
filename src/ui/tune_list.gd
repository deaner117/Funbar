extends Node3D
## Rows of the Tune registry (tune.gd) to adjust: a number's row ( name  -  slider  +  value
## Reset ), a button's row ( name  button ), in columns, scrolled with the bar at their right
## when there are more than fit. The menu's Tune page has one (one column of six rows: the rows
## not sent to a panel), and a TunePanel (tune_panel.gd) a bigger one, of one panel's rows, with
## each section's name over its rows. Its origin is the first row's left end; info, the line
## that lists the values changed, is placed by its owner.

const Kit := preload("res://src/core/kit.gd")
const Button3D := preload("res://src/ui/button3d.gd")
const Slider3D := preload("res://src/ui/slider3d.gd")
const Tune := preload("res://src/debug/tune.gd")
const KEY := Color(0.24, 0.28, 0.36)
const ROW_H := 0.052
const NAME_COLOR := Color(0.8, 0.8, 0.85)
const HEADER_COLOR := Color(0.95, 0.8, 0.45)
## Where a row's parts go, from its left end (the number's parts are worked out from cw).
const MINUS_X := 0.285
const BUTTON_X := 0.51

var main: Node
## Which rows: those sent to this panel ("": the menu's Tune page).
var panel := ""
var cols := 1
var shown := 6          # rows a column shows
var cw := 0.772         # a column's width
var gap := 0.04         # between columns
var step := 0.068       # row to row
## Each section's name on a row of its own over its rows (else each row says its section).
var headers := false
var info: Label3D

var _rows: Node3D
var _ui: Array = []     # per row: [entry, slider, value label, row node, Reset] (an action: [action, null, null, row, button]; a header: [{}, null, null, row, null])
var _built := ""        # what the rows were built for (the registry's version, its sizes)
var _scroll := 0        # the first row shown
var _bar: Slider3D
var _up: Button3D
var _down: Button3D


func build() -> void:
	_rows = Node3D.new()
	add_child(_rows)
	var sx := cols * cw + (cols - 1) * gap + 0.038
	var top := ROW_H / 2.0
	var bottom := -(shown - 1) * step - ROW_H / 2.0
	_up = _button(self, "^", Vector2(0.03, 0.035), Vector3(sx, top - 0.0175, 0), _on_scroll.bind(-1))
	_down = _button(self, "v", Vector2(0.03, 0.035), Vector3(sx, bottom + 0.0175, 0), _on_scroll.bind(1))
	# The scrollbar: a slider stood on its end (its right end at the top).
	_bar = Slider3D.new(top - bottom - 0.08, 0.03, func(v: float) -> void:
		_set_scroll(roundi((1.0 - v) * _most())))
	_bar.position = Vector3(sx, (top + bottom) / 2.0, 0)
	_bar.rotation.z = PI / 2.0
	add_child(_bar)
	info = Kit.add_label(self, "", 0.016, Vector3.ZERO, 0.0, Color(0.6, 0.6, 0.65))
	info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


func _button(parent: Node3D, text: String, size: Vector2, pos: Vector3, cb: Callable) -> Button3D:
	var b := Button3D.new(text, size, KEY, cb)
	b.position = pos
	parent.add_child(b)
	return b


func _text(parent: Node3D, text: String, height: float, pos: Vector3, color: Color, width := 0.0) -> Label3D:
	var l := Kit.add_label(parent, text, height, pos, 0.0, color)
	if width > 0.0:
		l.width = width / l.pixel_size
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


## How many rows there's room for at once.
func _slots() -> int:
	return shown * cols


## How far the rows can scroll (with columns, a whole column at a time, so they keep their
## places in them).
func _most() -> int:
	var over := maxi(0, _ui.size() - _slots())
	return ceili(float(over) / shown) * shown if cols > 1 else over


func _on_scroll(d: int) -> void:
	_set_scroll(_scroll + d * (shown if cols > 1 else 1))


func _set_scroll(first: int) -> void:
	if cols > 1:
		first = roundi(float(first) / shown) * shown
	_scroll = clampi(first, 0, _most())
	_place()


## Puts the rows shown in their places (down the first column, then the next) and hides the rest
## (hidden, they can't be pressed).
func _place() -> void:
	for i in _ui.size():
		var row: Node3D = _ui[i][3]
		var k := i - _scroll
		row.visible = k >= 0 and k < _slots()
		k = clampi(k, 0, _slots() - 1)
		row.position = Vector3((k / shown) * (cw + gap), -(k % shown) * step, 0)
	var scrolls := _most() > 0
	_bar.visible = scrolls
	_up.visible = scrolls
	_down.visible = scrolls
	_up.enabled = _scroll > 0
	_down.enabled = _scroll < _most()
	_bar.set_value(1.0 - float(_scroll) / maxf(_most(), 1))


## Rebuilds the rows when the registry has changed, then shows the values.
func refresh() -> void:
	var tune: Node = main.get("tune") if main != null else null
	if tune == null or _rows == null:
		return
	var key := "%d/%d/%d" % [tune.version, tune.live().size(), tune.live_actions().size()]
	if key != _built:
		_built = key
		for c in _rows.get_children():
			c.queue_free()
		_ui.clear()
		var section := ""
		for r: Dictionary in tune.rows(panel):
			if headers and r.section != section:
				section = r.section
				# A section starts the next column rather than leave its name at a column's
				# foot (spaces fill the rest of this one).
				var at := _ui.size() % shown
				if cols > 1 and at > 0 and at >= shown - 3:
					for i in shown - at:
						var gap_row := Node3D.new()
						_rows.add_child(gap_row)
						_ui.append([{}, null, null, gap_row, null])
				var h := Node3D.new()
				_rows.add_child(h)
				var l := _text(h, section, 0.022, Vector3(0.015, -0.006, 0), HEADER_COLOR)
				l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
				_ui.append([{}, null, null, h, null])
			if r.has("method"):
				_action_row(r)
			else:
				_row(r)
	_set_scroll(_scroll)
	values()


## A row's name: with headers, its label alone, wrapped to fit before its controls; else its
## section and label on two lines.
func _name(row: Node3D, r: Dictionary) -> void:
	var l: Label3D
	if headers:
		# (Left-aligned, a label's left edge is at its position, wrapped or not.)
		l = _text(row, str(r.label), 0.018, Vector3(0.015, 0, 0), NAME_COLOR, MINUS_X - 0.04)
	else:

		l = _text(row, "%s:\n%s" % [r.section, r.label], 0.017, Vector3(0.025, 0, 0), NAME_COLOR)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT


func _row(e: Dictionary) -> void:
	var tune: Node = main.tune
	var row := Node3D.new()
	_rows.add_child(row)
	_name(row, e)
	var reset_x := cw - 0.037
	var val_x := reset_x - 0.09
	var plus_x := val_x - 0.07
	var s_from := MINUS_X + 0.025
	var s_to := plus_x - 0.025
	_button(row, "-", Vector2(0.04, 0.045), Vector3(MINUS_X, 0, 0), func() -> void:
		tune.nudge(e, -1.0)
		values())
	var s := Slider3D.new(s_to - s_from, 0.045, func(v: float) -> void:
		tune.set_value(e, lerpf(e.lo, e.hi, v))
		values())
	s.position = Vector3((s_from + s_to) / 2.0, 0, 0)
	row.add_child(s)
	_button(row, "+", Vector2(0.04, 0.045), Vector3(plus_x, 0, 0), func() -> void:
		tune.nudge(e, 1.0)
		values())
	# (A choice shows a name: smaller, wrapped to fit between + and Reset.)
	var val: Label3D
	if e.has("names"):
		val = _text(row, "", 0.014, Vector3(val_x, 0, 0), Color.WHITE, 0.1)
	else:
		val = _text(row, "", 0.021, Vector3(val_x, 0, 0), Color.WHITE)
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var reset := _button(row, "Reset", Vector2(0.07, 0.045), Vector3(reset_x, 0, 0), func() -> void:
		tune.reset(e)
		values())
	_ui.append([e, s, val, row, reset])


## An action's row (tune.add_action): its name and a button that runs it.
func _action_row(a: Dictionary) -> void:
	var tune: Node = main.tune
	var row := Node3D.new()
	_rows.add_child(row)
	_name(row, a)
	var go := _button(row, str(a.get("button", "Start / stop")), Vector2(0.2, 0.045), Vector3(BUTTON_X, 0, 0), func() -> void:
		tune.run(a)
		refresh.call_deferred())   # (it may have changed numbers, or renamed itself)
	_ui.append([a, null, null, row, go])


## The rows' sliders, values and Reset buttons, and the line of changes.
func values() -> void:
	var tune: Node = main.get("tune") if main != null else null
	if tune == null:
		return
	var changed := PackedStringArray()
	for row: Array in _ui:
		if row[1] == null:
			continue   # (an action or a header)
		var e: Dictionary = row[0]
		var v: float = tune.value(e)
		var moved := not is_equal_approx(v, e.default)
		(row[1] as Slider3D).set_value(inverse_lerp(e.lo, e.hi, v) if e.hi > e.lo else 0.0)   # (a choice of one)
		var t := Tune.text(e, v)
		var val := row[2] as Label3D
		if val.text != t:
			val.text = t
		val.modulate = Color(1.0, 0.85, 0.45) if moved else Color.WHITE
		if (row[4] as Button3D).active != moved:
			(row[4] as Button3D).active = moved
		if moved and not e.has("names"):
			changed.append("%s %s" % [e.prop, t])
	var t := ""
	if _ui.is_empty():
		t = "Nothing to tune right now (a script offers a number with main.tune.add)."
	elif changed.is_empty():
		t = "Drag a slider (hold the trigger or pinch) or use - and +. Not saved: a restart goes back to the code's values."
	else:
		t = "Changed: " + ", ".join(changed)
	if info.text != t:
		info.text = t
