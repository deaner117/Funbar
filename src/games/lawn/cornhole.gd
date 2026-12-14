extends "res://src/games/lawn/lawn_game.gd"
## Cornhole with the score kept: the boards and bags are props.gd's (shown only while this game
## is on). Red's four bags start by the near board, Blue's by the far one; each side throws at
## the other board. A bag in the hole is 3, one on the board 1. Once a side's four bags are out
## of its pile and lying still, that's its round; with both rounds in, only the difference
## counts (cancellation), and the bags go back to their piles. First to 21.

const STILL := 1.2      # seconds every bag of a round lies still before it's scored
const BACK := 2.5       # then the bags go back after this long

var _bags: Array = []   # props.gd's bags: Red's four, then Blue's
var _boards: Array = []
var _out: Array = []    # each bag picked up since it was last put back
var _still: Array = []
var _last: Array = []
var _back := [0.0, 0.0]


func build() -> void:
	title = "CORNHOLE"
	target = 21
	how = "Red's bags start by the near board, Blue's by the far one: throw them at the other board. In the hole 3, on the board 1. When both sides have thrown their four, only the difference scores. First to 21."
	_bags = lg.props.props_of("bag")
	_boards = lg.props.cornhole_boards()
	for b: Node3D in _bags:
		_out.append(false)
		_still.append(0.0)
		_last.append(b.global_position)


func set_active(on: bool) -> void:
	super(on)
	lg.props.set_cornhole(on)


func return_all() -> void:
	for b: Node in _bags:
		lg.props.return_home(b)
	for k in _out.size():
		_out[k] = false
	_back = [0.0, 0.0]


func referee(delta: float) -> void:
	var changed := false
	var me: int = main.me()
	for k in _bags.size():
		var b = _bags[k]   # a props.gd Prop
		var p: Vector3 = b.global_position
		var held: bool = b.hand != null or b.remote_held
		_still[k] = 0.0 if held or p.distance_to(_last[k]) > 0.0004 else _still[k] + delta
		_last[k] = p
		if held:
			_out[k] = true
			var who: int = me if b.hand != null else b.owner_slot
			var team := k / 4
			if team_slot[team] != who:
				team_slot[team] = who
				changed = true
	for team in 2:
		if _back[team] > 0.0:
			_back[team] -= delta
			if _back[team] <= 0.0:
				for k in range(team * 4, team * 4 + 4):
					lg.props.return_home(_bags[k])
			continue
		var done := true
		for k in range(team * 4, team * 4 + 4):
			if not _out[k] or _still[k] < STILL:
				done = false
		if not done:
			continue
		var pts := 0
		for k in range(team * 4, team * 4 + 4):
			pts += _points(_bags[k])
			_out[k] = false
		round_done(team, pts)
		_back[team] = BACK
		changed = true
	if changed:
		lg.send_state(self)


func in_play(team: int) -> bool:
	for k in range(team * 4, team * 4 + 4):
		if _out[k]:
			return true
	return false


## What a bag lying here scores: 3 through the hole (under the board), 1 on top of it.
func _points(b: Node3D) -> int:
	var best := 0
	for board: Node3D in _boards:
		var l := board.to_local(b.global_position)
		if absf(l.x) < 0.1 and absf(l.z + 0.37) < 0.1 and l.y < -0.02 and l.y > -0.45:
			return 3
		if absf(l.x) < 0.31 and absf(l.z) < 0.61 and l.y > -0.01 and l.y < 0.09:
			best = 1
	return best
