extends RigidBody3D
## Something you throw in a backyard game (lawn_games.gd): a bocce ball, a bola, a pong ball, a
## dart, a disc. Like the basketballs, whoever last grabbed it simulates it and streams it to
## everyone else, who show it kinematically. Balls are real rigid bodies; the rest (`custom`)
## are always kinematic and their game moves them itself (game.simulate).

var lg: Node            # lawn_games.gd
var game: Node          # its game (lawn_game.gd)
var index := 0          # in lg.things, the same on every headset
var team := -1          # 0 red, 1 blue, -1 neither (the pallino, the pong balls)
var radius := 0.05      # grabbed within this of its origin
var custom := false
var home := Transform3D.IDENTITY
var owner_slot := 0
var hand: Node = null
var hold := Transform3D.IDENTITY
var remote_held := false
var target := Transform3D.IDENTITY
var target_v := Vector3.ZERO
var vel := Vector3.ZERO     # a custom thing's velocity
var send_in := 0.0
var moving_for := 0.0
## Let go since it was last put home (this round), and by whom.
var thrown := false
var thrower := -1
## How long it has sat still (worked out on every headset from where it is shown).
var still_for := 0.0
var last_pos := Vector3.ZERO
## The game's own state for it (a bola's second ball, where a dart stuck...).
var data := {}
var range_grab := true   # (Settings > Range grab)


func grab_distance(p: Vector3) -> float:
	return lg.thing_distance(self, p)


func on_grab(h: Node) -> bool:
	return lg.grab(self, h)


func on_release(h: Node) -> void:
	lg.let_go(self, h)


func speed() -> float:
	if hand != null or remote_held:
		return 1.0
	return vel.length() if custom or freeze else linear_velocity.length()
