extends Node
## Live tuning: numbers any script offers up to be adjusted from the menu's Tune page while you
## play (sliders and - / + buttons), to find the right values on the headset without
## rebuilding. Then put the values you settle on into the code.
##
##     main.tune.add("Teal guest", "Iris edge", self, "IRIS", 0.2, 0.5, 0.005)
##
## changes self.IRIS (a var, not a const) as you move its slider. Nothing is saved: a restart
## goes back to the code's values. Each change is printed ("Tune: ..."), so the values can be
## read off the headset's log as well as the page (adb logcat -s godot), and all the values
## changed so far are kept in user://tune.txt (adb shell run-as com.homebrew.hangoutmansion cat
## files/tune.txt).

## Bumped whenever an entry is added or removed, so the Tune page knows to rebuild.
var version := 0
## [{section, label, target, prop, lo, hi, step, default}], in the order added.
var entries: Array[Dictionary] = []
var _to_print := {}   # entry index -> true: changed since the last print
## Where the values changed so far are written as they change (each run starts it afresh).
const SAVE_TO := "user://tune.txt"


var _seq := 0         # counts what's added (the order of the rows at the top)
var _panel_of := {}   # target -> the panel its rows go to (use_panel)


## Sends the rows target adds from now on to a panel of their own (tune_panel.gd, a bigger one
## you can move, opened with main.toggle_tune_panel(name)) instead of the menu's Tune page.
## "" sends them back to the page.
func use_panel(target: Object, panel: String) -> void:
	_panel_of[target] = panel


## Offers target.prop (a float var) for tuning between lo and hi, in steps of step (0: a
## hundredth of the range). section groups entries on the page (a character, a system).
## top: at the top of the page, with the other top rows (buttons too) in the order added.
## Adding the same target and prop again replaces the old entry, in its place (a panel lists rows
## in the order added: a row re-added at the end would start its section again there).
func add(section: String, label: String, target: Object, prop: String, lo: float, hi: float, step := 0.0, top := false) -> void:
	var seq := -1
	for e: Dictionary in entries:
		if e.target == target and e.prop == prop:
			seq = e.seq
	remove(target, prop)
	if seq < 0:
		_seq += 1
		seq = _seq
	entries.append({"section": section, "label": label, "target": target, "prop": prop,
		"lo": lo, "hi": hi, "step": step if step > 0.0 else (hi - lo) / 100.0,
		"default": float(target.get(prop)), "top": top, "seq": seq, "panel": _panel_of.get(target, "")})
	version += 1


## Offers a choice among names: target.prop is the chosen one's index (a float), and the page
## shows its name.
func add_choice(section: String, label: String, target: Object, prop: String, names: PackedStringArray, top := false) -> void:
	add(section, label, target, prop, 0.0, float(names.size() - 1), 1.0, top)
	entries[-1]["names"] = names


## Changes a choice's names (say one added), keeping its place on the page.
func set_names(target: Object, prop: String, names: PackedStringArray) -> void:
	for e: Dictionary in entries:
		if e.target == target and e.prop == prop:
			e.names = names
			e.hi = float(names.size() - 1)
			version += 1


func remove(target: Object, prop: String) -> void:
	for i in range(entries.size() - 1, -1, -1):
		if entries[i].target == target and entries[i].prop == prop:
			entries.remove_at(i)
			version += 1


## The entries whose target still exists.
func live() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for e: Dictionary in entries:
		if is_instance_valid(e.target):
			out.append(e)
	return out


## Actions on the page (buttons, listed before the numbers): [{section, label, target, method,
## args}].
var actions: Array[Dictionary] = []


## Offers a button (its text button) that calls target.method(args...), say to start a movement on command
## while its numbers are tuned. Adding the same target, method and args again replaces the old one.
func add_action(section: String, label: String, target: Object, method: String, args := [], button := "Start / stop", top := false) -> void:
	var seq := -1
	for a: Dictionary in actions:
		if a.target == target and a.method == method and a.args == args:
			seq = a.seq
	remove_action(target, method, args)
	if seq < 0:
		_seq += 1
		seq = _seq
	actions.append({"section": section, "label": label, "target": target, "method": method, "args": args, "button": button,
		"top": top, "seq": seq, "panel": _panel_of.get(target, "")})
	version += 1


## Changes an action's name on the page (say to show a count), keeping its place.
func relabel_action(target: Object, method: String, label: String) -> void:
	for a: Dictionary in actions:
		if a.target == target and a.method == method and a.label != label:
			a.label = label
			version += 1


func remove_action(target: Object, method: String, args := []) -> void:
	for i in range(actions.size() - 1, -1, -1):
		if actions[i].target == target and actions[i].method == method and actions[i].args == args:
			actions.remove_at(i)
			version += 1


## The actions whose target still exists.
func live_actions() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for a: Dictionary in actions:
		if is_instance_valid(a.target):
			out.append(a)
	return out


## A page's rows in order (panel "": the menu's Tune page, else that panel's): the top ones
## (buttons and numbers, in the order added), then the other buttons, then the other numbers. A
## panel's rows are all in the order added. A button's row has a "method".
func rows(panel := "") -> Array[Dictionary]:
	var top: Array[Dictionary] = []
	var rest: Array[Dictionary] = []
	for list: Array[Dictionary] in [live_actions(), live()]:
		for r: Dictionary in list:
			if r.get("panel", "") != panel:
				continue
			if r.get("top", false) or panel != "":
				top.append(r)
			else:
				rest.append(r)
	top.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return x.seq < y.seq)
	top.append_array(rest)
	return top


func run(a: Dictionary) -> void:
	if is_instance_valid(a.target):
		a.target.callv(a.method, a.get("args", []))

func value(e: Dictionary) -> float:
	return float(e.target.get(e.prop)) if is_instance_valid(e.target) else 0.0


## Sets entry e to v, kept in its range and snapped to its step.
func set_value(e: Dictionary, v: float) -> void:
	if not is_instance_valid(e.target):
		return
	v = clampf(snappedf(v - e.lo, e.step) + e.lo, e.lo, e.hi)
	if is_equal_approx(v, value(e)):
		return
	e.target.set(e.prop, v)
	_to_print[e] = true


## Moves entry e by n steps.
func nudge(e: Dictionary, n: float) -> void:
	set_value(e, value(e) + n * float(e.step))


func reset(e: Dictionary) -> void:
	set_value(e, e.default)


## The value as text, with as many decimals as its step needs.
static func text(e: Dictionary, v: float) -> String:
	if e.has("names"):
		var names: PackedStringArray = e.names
		return names[clampi(roundi(v), 0, names.size() - 1)]
	var s: float = e.step
	var places := 0
	# (A tiny tolerance: at 0.0001 the old one, 0.0001, gave 0 places and showed it as "0".)
	while places < 5 and absf(s - roundf(s)) > 1e-6:
		s *= 10.0
		places += 1
	return ("%." + str(places) + "f") % v


## Every entry that's moved from its code value, as "Section / label (prop): value" lines.
func changes() -> PackedStringArray:
	var out := PackedStringArray()
	for e: Dictionary in live():
		if not is_equal_approx(value(e), e.default):
			out.append("%s / %s (%s): %s" % [e.section, e.label, e.prop, text(e, value(e))])
	return out


func _process(_delta: float) -> void:
	# Printed a few times a second at most, so a slider's drag doesn't flood the log.
	if _to_print.is_empty() or Engine.get_process_frames() % 30 != 0:
		return
	for e: Dictionary in _to_print:
		print("Tune: %s / %s (%s) = %s (code: %s)" % [e.section, e.label, e.prop, text(e, value(e)), text(e, e.default)])
	_to_print.clear()
	# The headset's log soon drops old lines, so every value changed so far is also kept in a
	# file (adb shell run-as com.homebrew.hangoutmansion cat files/tune.txt).
	var f := FileAccess.open(SAVE_TO, FileAccess.WRITE)
	if f:
		f.store_string("\n".join(changes()) + "\n")
