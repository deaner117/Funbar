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


## Offers target.prop (a float var) for tuning between lo and hi, in steps of step (0: a
## hundredth of the range). section groups entries on the page (a character, a system).
## Adding the same target and prop again replaces the old entry.
func add(section: String, label: String, target: Object, prop: String, lo: float, hi: float, step := 0.0) -> void:
	remove(target, prop)
	entries.append({"section": section, "label": label, "target": target, "prop": prop,
		"lo": lo, "hi": hi, "step": step if step > 0.0 else (hi - lo) / 100.0,
		"default": float(target.get(prop))})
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
func add_action(section: String, label: String, target: Object, method: String, args := [], button := "Start / stop") -> void:
	remove_action(target, method, args)
	actions.append({"section": section, "label": label, "target": target, "method": method, "args": args, "button": button})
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
	var s: float = e.step
	var places := 0
	while places < 5 and absf(s - roundf(s)) > 0.0001:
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
