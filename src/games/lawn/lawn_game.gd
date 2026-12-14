extends Node3D
## One backyard game (lawn_games.gd): its fixtures, its throwables (lawn_thing.gd), its rules
## and its score. The base keeps Red's and Blue's score, who's playing for each (the names on
## the board), the line under the score, and rounds scored with cancellation (cornhole, ladder
## ball: when both sides have thrown a round, only the difference counts).
## Games override what they need: build (fixtures, then things), the referee (on the host's
## headset only: it decides scores and sends them with lg.send_state), and the hooks lg calls.

const Kit := preload("res://src/core/kit.gd")
const Thing := preload("res://src/games/lawn/lawn_thing.gd")
const TEAMS := ["RED", "BLUE"]
const RED := Color(0.85, 0.16, 0.13)
const BLUE := Color(0.2, 0.42, 0.92)
const GROUND := -0.05
const G := Vector3(0, -9.8, 0)

var lg: Node
var main: Node
var index := 0
var title := ""
var how := ""            # the rules, on the stand
var target := 0          # first to this many (0: no target)
var exact := false       # ...exactly: a round that goes over doesn't count
var things: Array = []
var scores := [0, 0]
var team_slot := [-1, -1]   # who last threw for each side
var status := ""
var over := false
var active := false
## Rounds with cancellation: a side's round points waiting for the other side's (-1: none),
## and whether each side has thrown at all this game.
var pending := [-1, -1]
var played := [false, false]
## What each side scored on each of its turns (a round, a frame, a hole...), in order: the cells of
## the scoreboard's table.
var turns := [[], []]


func build() -> void:
	pass


func set_active(on: bool) -> void:
	active = on
	visible = on
	process_mode = Node.PROCESS_MODE_INHERIT if on else Node.PROCESS_MODE_DISABLED
	if not on:
		for t: Thing in things:
			if t.hand != null:
				t.hand.held = null
				t.hand = null


## A new thing of this game (add its shape and look, then lg.register is called here).
func add_thing(team: int, home: Transform3D, radius: float, custom: bool) -> Thing:
	var t := Thing.new()
	t.game = self
	t.team = team
	t.home = home
	t.radius = radius
	t.custom = custom
	add_child(t)
	t.global_transform = home
	things.append(t)
	return t


# ---------------------------------------------------------------- hooks (lawn_games.gd calls)

func distance(t: Thing, p: Vector3) -> float:
	return t.global_position.distance_to(p) - t.radius


func hold_for(t: Thing, hand: Node) -> Transform3D:
	return (hand.global_transform as Transform3D).affine_inverse() * t.global_transform


func on_grabbed(_t: Thing) -> void:
	pass


func on_thrown(_t: Thing, _hand: Node, _v: Vector3) -> void:
	pass


## In a hand (on its holder's headset).
func held_step(_t: Thing, _delta: float) -> void:
	pass


## Shown from someone else's updates.
func follow_step(_t: Thing, _delta: float) -> void:
	pass


## A custom thing of ours, loose: move it.
func simulate(_t: Thing, _delta: float) -> void:
	pass


## Every tick for the things this headset has.
func own_step(_t: Thing, _delta: float) -> void:
	pass


## It has just been put back home (on every headset).
func on_home(_t: Thing) -> void:
	pass


## Every tick while this game is on (every headset): looks.
func tick(_delta: float) -> void:
	pass


## The host's headset only, while the game isn't over: watch for scores.
func referee(_delta: float) -> void:
	pass


func pack_extra(_t: Thing) -> Variant:
	return null


func unpack_extra(_t: Thing, _x: Variant) -> void:
	pass


func on_event(_e: String, _d: Variant, _from: int) -> void:
	pass


## The scoreboard's title.
func board_title() -> String:
	var t := title
	if target > 0:
		t += "   -   first to %d%s" % [target, " exactly" if exact else ""]
	return t


## The table's cells for a side: what it scored on each turn so far.
func cells(team: int) -> Array:
	return (turns[team] as Array).map(func(x: Variant) -> String: return str(x))


## How many cells a row has (a side with more turns shows its latest).
func columns() -> int:
	return 10


## Labels over the cells (none: just the turns in order).
func headers() -> Array:
	return []


## The last column: its label, and each side's figure there.
func total_header() -> String:
	return "TOTAL"


func total_text(team: int) -> String:
	return str(scores[team])


## The scoreboard as text: [title, Red's row, Blue's row, the line under them] (for logs and tests).
func board() -> Array:
	var rows := []
	for team in 2:
		rows.append("%s  | %s |  %s %s" % [lg.team_name(team, team_slot[team]), " ".join(cells(team)), total_header().to_lower(), total_text(team)])
	return [board_title(), rows[0], rows[1], status]


## A side's turn scored (the referee).
func add_turn(team: int, v: Variant) -> void:
	turns[team].append(v)


# ---------------------------------------------------------------- the referee's helpers

## Starts again (the referee): scores to 0 and everything home.
func new_game() -> void:
	scores = [0, 0]
	over = false
	pending = [-1, -1]
	played = [false, false]
	team_slot = [-1, -1]
	turns = [[], []]
	status = "New game"
	reset()
	return_all()
	lg.send_state(self)


## The game's own state back to the start (new_game).
func reset() -> void:
	pass


func return_all() -> void:
	for t: Thing in things:
		lg.put_home(t)


func state() -> Dictionary:
	var d := {"sc": scores, "ts": team_slot, "m": status, "o": over, "pe": pending, "pl": played, "tu": turns}
	write_state(d)
	return d


func apply(d: Dictionary) -> void:
	var sc: Array = d.get("sc", [0, 0])
	scores = [int(sc[0]), int(sc[1])]
	var ts: Array = d.get("ts", [-1, -1])
	team_slot = [int(ts[0]), int(ts[1])]
	status = str(d.get("m", ""))
	over = bool(d.get("o", false))
	var pe: Array = d.get("pe", [-1, -1])
	pending = [int(pe[0]), int(pe[1])]
	var pl: Array = d.get("pl", [false, false])
	played = [bool(pl[0]), bool(pl[1])]
	var tu: Array = d.get("tu", [[], []])
	turns = [(tu[0] as Array).duplicate(), (tu[1] as Array).duplicate()] if tu.size() == 2 else [[], []]
	read_state(d)


func write_state(_d: Dictionary) -> void:
	pass


func read_state(_d: Dictionary) -> void:
	pass


## Who's throwing for each side (from the things they let go): true if it changed.
func note_throwers() -> bool:
	var changed := false
	for t: Thing in things:
		if t.thrown and t.thrower >= 0 and t.team >= 0 and team_slot[t.team] != t.thrower:
			team_slot[t.team] = t.thrower
			changed = true
	return changed


## A side has finished a round worth `pts`. Once both sides have (or the other side isn't
## playing at all), the difference goes to whoever scored more.
func round_done(team: int, pts: int) -> void:
	add_turn(team, pts)
	played[team] = true
	pending[team] = pts
	var other := 1 - team
	if pending[other] < 0 and (played[other] or in_play(other)):
		status = "%s's round: %d.  Waiting for %s's" % [TEAMS[team], pts, TEAMS[other]]
		return
	var r := maxi(pending[0], 0)
	var b := maxi(pending[1], 0)
	pending = [-1, -1]
	if not played[other]:
		award(team, pts, "%d this round" % pts)
		return
	if r == b:
		status = "Round %d - %d: it cancels out" % [r, b]
		return
	award(0 if r > b else 1, absi(r - b), "round %d - %d" % [r, b])


## Whether a side has something thrown or in hand this round (so its round is coming).
func in_play(team: int) -> bool:
	for t: Thing in things:
		if t.team == team and (t.thrown or t.hand != null or t.remote_held):
			return true
	return false


## Points to a side, with why (for the board); a win when it reaches the target.
func award(team: int, pts: int, why: String) -> void:
	if pts <= 0:
		status = why
		return
	if exact and target > 0 and scores[team] + pts > target:
		status = "%s would go over %d (%s): no score" % [TEAMS[team], target, why]
		return
	scores[team] += pts
	status = "%s +%d  (%s)" % [TEAMS[team], pts, why]
	if target > 0 and scores[team] >= target:
		over = true
		status = "%s WINS %d - %d!   Press New game to play again" % [TEAMS[team], scores[team], scores[1 - team]]
		main.notify("%s wins %s!" % [TEAMS[team], title.capitalize()])


## A MultiMesh for this game's moving parts (instances placed each tick), drawn wherever they are.
func moving_multimesh(mesh: Mesh, count: int, m: Material, colored := false) -> MultiMesh:
	var xfs: Array[Transform3D] = []
	for i in count:
		xfs.append(Transform3D(Basis.IDENTITY, Vector3(0, -50, 0)))
	var colors := []
	if colored:
		colors.resize(count)
		colors.fill(Color.WHITE)
	var mi := Kit.add_multimesh(self, mesh, xfs, m, colors)
	mi.custom_aabb = AABB(Vector3(-20, -60, 0), Vector3(40, 80, 60))
	return mi.multimesh


## A thin box from p to q (a rope segment, a line), as a unit cube's transform.
static func segment(p: Vector3, q: Vector3, thick: float) -> Transform3D:
	var d := q - p
	var l := d.length()
	if l < 0.0001:
		return Transform3D(Basis.IDENTITY.scaled(Vector3(thick, 0.0001, thick)), p)
	var y := d / l
	var x := y.cross(Vector3.UP if absf(y.y) < 0.9 else Vector3.RIGHT).normalized()
	var z := x.cross(y)
	return Transform3D(Basis(x * thick, y * l, z * thick), (p + q) * 0.5)
