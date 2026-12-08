extends Node3D
## The hot tub on the lawn: a cosy tub sunk into a cedar deck, with rounded sides so everyone
## on the curved benches faces the middle, clear, steaming, bubbling water lit from underneath,
## a flat solid lip all round (set a drink on it), stairs with handrails down into it at the
## front, and a swim-up bar across the straight back. The bartender (a second bartender.gd,
## "bt2") works the bar from a sunken service pit behind the counter; underwater stools face it.
## Walk in down the stairs (or over the side): the floor drops step by step, so the water
## comes to your chest sitting on a real chair (about your waist standing) with your head well
## out. While you're in it the water refracts what's under it, so the steps, benches and
## friends' bodies wobble; from outside it's see-through instead (cheaper: see WATER_SHADER).
## JETS and LIGHTS are shared ("ht_" messages). Where people are needs nothing extra: their
## heads are synced anyway, so friends in the tub show low in the water.
## seat_transform() gives bench spots for characters (NPCs) to sit on.
## Local frame: the stairs are at the front (+z), the bar at the back (-z). The round sides are
## arcs about (0, ZC); angles are measured from +z toward +x. The node sits on the lawn
## (y = -0.05), so local y = world y + 0.05, and the player's floor outside is GROUND.

const Kit := preload("res://src/core/kit.gd")
const Fire := preload("res://src/hangout/fire.gd")
const Button3D := preload("res://src/ui/button3d.gd")
const HotTubBather := preload("res://src/characters/hot_tub_bather.gd")
const HotTubGuest := preload("res://src/characters/hot_tub_guest.gd")
const HotTubSitter := preload("res://src/characters/hot_tub_sitter.gd")

const GROUND := 0.05      # the player's floor (world y 0) in local coordinates
const DECK_Y := 0.12      # top of the deck
const DECK := Rect2(-2.5, -3.35, 5.0, 6.95)   # deck x, z (mansion cuts the lawn out under it)
const R := 1.755          # the round sides' inside face: a circle about (0, ZC) (was 1.35: 30% roomier)
const ZC := 0.1
const WALL := 0.12
const RO := R + WALL      # outside of the walls
const RF := RO + 0.04     # outside of the cedar facing above the deck
const RL := RO + 0.1      # outer edge of the lip
const Z_BACK := ZC - 1.365   # the straight back wall, under the bar counter (scaled with R)
const Z_FRONT := 2.5      # the inside of the front wall: the sill you step over into the tub
const RIM_Y := 0.43       # top of the walls; the lip sits on them
const LIP_TOP := RIM_Y + 0.06
const WATER_Y := 0.35
const DEPTH := 0.92       # chest-high sitting on a chair, waist-high standing
const FLOOR_Y := WATER_Y - DEPTH
const BENCH_Y := FLOOR_Y + 0.57   # seat height: high enough that a guest's elbows reach the lip
const BENCH_R := R - 0.4  # the benches curve along the sides, from BENCH_R out to the wall,
const BENCH_A := Vector2(0.85, 2.2)   # between these angles on each side
const STAIR_HALF := 0.6   # stairs: |x| < STAIR_HALF, in an alcove at the front
# Treads down from the sill (LIP_TOP) to the floor, about 18 cm each: [inner edge z, top].
const STAIRS := [[2.22, 0.313], [1.94, 0.137], [1.66, -0.04], [1.38, -0.217], [1.1, -0.393]]
const STEP_TOP := 0.3     # the step up from the deck to the sill, outside the front wall
const STEP_HALF := STAIR_HALF + WALL + 0.04
const STEP_Z := Z_FRONT + WALL + 0.4   # its outer edge
const COUNTER_TOP := FLOOR_Y + 1.10   # the bar counter: bar height for the bartender in the pit
const COUNTER_Z := Vector2(Z_BACK - 0.25, Z_BACK + 0.18)
const PIT := Rect2(-1.0, Z_BACK - 1.15, 2.0, 0.9)   # the service pit's floor (x, z), at FLOOR_Y
const BAR_HOME := Vector3(0, FLOOR_Y, Z_BACK - 0.65)
## Steps down from the lawn into the service pit, on its -x side: they run in +x from the deck's
## edge (x = DECK's left), between these z, and each tread is [inner edge x, top]; past the last
## edge it's the pit's floor (FLOOR_Y). Four 15.5 cm steps.
const PIT_STEPS_Z := Vector2(PIT.position.y, COUNTER_Z.x - 0.12)
const PIT_STEPS := [[-2.125, GROUND - 0.155], [-1.75, GROUND - 0.31], [-1.375, GROUND - 0.465]]
## Tiki torches standing on the deck at either end of the bar counter (x, z).
const TORCHES := [Vector2(-1.75, -1.3), Vector2(1.75, -1.3)]
const SEATS := 6
## How much higher each seat's stretch of bench is than BENCH_Y (seat order as seat_transform):
## the bather's is raised so her arm rests on the lip from a natural shoulder height, and the
## teal guest's by 2 cm, so she sits a little higher in the water.
const SEAT_RAISE := [0.0, 0.02, 0.07, 0.0, 0.0, 0.0]
## How much lower each seat's stretch of bench is built than where its guest sits
## (seat_height): the two bench guests' hips and thighs sank about 5 cm into theirs.
const SEAT_SINK := [0.0, 0.055, 0.055, 0.0, 0.0, 0.0]
const GUEST_SEAT := 2   # where the guest hot_tub_bather.gd sits: left side, middle
const GUEST2_SEAT := 1  # where the realistic guest (hot_tub_guest.gd) sits: back right, by the bar
const SITTER_A := 0.85  # where the guest on the lip (hot_tub_sitter.gd) sits: front right, clear
const SITTER_R := R + 0.06   # of the stair rail (angle and radius as lip_point)
## Beers waiting on the lip (grabbable props, see beer_homes): angles round the tub.
const BEERS := [1.3, -0.95]
## Cardboard boxes piled on the deck behind the bottle shelf, hiding the GUESTS button (see
## box_homes): [x, z, size, yaw], each sitting on the deck or, with a 5th entry, on that height.
const BOXES := [[-0.205, -3.0, Vector3(0.42, 0.34, 0.36), 0.03], [0.225, -2.99, Vector3(0.4, 0.34, 0.34), -0.05],
	[0.02, -3.02, Vector3(0.36, 0.27, 0.3), 0.12, 0.345], [0.66, -3.06, Vector3(0.28, 0.22, 0.26), 0.35]]
# Kegs (x, z, floor y, turn): one on the deck beside the boxes, one in the pit's +x corner
# between the back bar and the counter, past the end of the bartender's walk.
const KEGS := [[-0.72, -3.07, DECK_Y, 0.6], [0.78, -1.82, FLOOR_Y, 2.2]]
const LIGHTS := [
	["OFF", Color(0, 0, 0)],
	["AQUA", Color(0.2, 0.85, 1.0)],
	["VIOLET", Color(0.68, 0.32, 1.0)],
	["RAINBOW", Color(1, 1, 1)],
]

## Clear water, with foam and popping bubbles from the jets and a fresnel sheen of the sunset
## sky at grazing angles. With REFRACT defined, what's under the surface (the screen behind it)
## is sampled with an offset taken from the wave normals, so the tub's inside wobbles like real
## water. That read of the screen is costly on the Quest (60-70 fps with the house in view), so
## it's only used while your head is over the tub's deck; otherwise the water is see-through
## instead, tinted to look as close to it as a blend can.
const WATER_SHADER := """
shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_opaque, shadows_disabled, specular_disabled;   // no specular: see Kit.SAFE_LIGHT
#ifdef REFRACT
uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;
#endif
uniform vec4 tint : source_color = vec4(0.55, 0.85, 0.85, 1.0);
uniform vec4 glow : source_color = vec4(0.2, 0.85, 1.0, 1.0);
uniform vec4 sky : source_color = vec4(0.95, 0.68, 0.62, 1.0);
uniform float glow_on = 1.0;
uniform float jets = 1.0;
uniform vec3 centre = vec3(0.0);
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	mat2 m = mat2(vec2(1.6, 1.2), vec2(-1.2, 1.6));
	for (int i = 0; i < 3; i++) {
		v += a * noise(p);
		p = m * p;
		a *= 0.5;
	}
	return v;
}
void fragment() {
	vec3 w = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec2 p = w.xz - centre.xz;
	float r = length(p);
	float t = TIME;
	// Waves: gentle when the jets are off, choppy when they're on.
	float k = 0.05 + 0.09 * jets;
	vec3 n = normalize(vec3(
		(sin(p.x * 9.0 + t * 2.0) + sin(p.y * 11.0 - t * 2.4) + 0.6 * sin((p.x + p.y) * 17.0 + t * 3.1)) * k,
		1.0,
		(cos(p.x * 8.0 - p.y * 5.0 - t * 2.2) + 0.6 * cos(p.y * 15.0 + t * 2.7)) * k));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	vec3 flat_n = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
#ifdef REFRACT
	// Refraction: look up what's behind the surface, bent by the waves.
	vec2 uv = clamp(SCREEN_UV + (NORMAL.xy - flat_n.xy) * 0.03, vec2(0.0), vec2(1.0));   // was 0.06: too wobbly
	vec3 under = textureLod(screen_tex, uv, 0.0).rgb;
	vec3 water = under * tint.rgb + glow.rgb * glow_on * 0.06;
#else
	// A thin dark teal over what is under it (40% of it): close to the refracting tint,
	// which multiplies what's below by tint, without lifting dark things to a milky cyan.
	vec3 water = vec3(0.0, 0.3, 0.36) + glow.rgb * glow_on * 0.06;
#endif
	// Churning foam, more out toward the walls where the jets are, and bubbles popping.
	float warp = fbm(p * 3.0 - vec2(t * 0.5, t * 0.3));
	float churn = fbm(p * 6.0 + vec2(t * 1.1, -t * 0.8) + warp * 1.5);
	float edge = smoothstep(0.8, 1.8, r);
	float foam = smoothstep(0.55, 0.8, churn + edge * 0.15) * jets;
	vec2 cell = p * 16.0;
	vec2 id = floor(cell);
	float h = hash(id);
	float phase = fract(t * (0.6 + h) + h * 7.0);
	vec2 off = vec2(hash(id + 3.1), hash(id + 7.7)) - 0.5;
	float d = length(fract(cell) - 0.5 - off * 0.5);
	float bubble = smoothstep(0.06, 0.0, abs(d - 0.14 * phase)) * step(0.78 - 0.35 * jets, h) * (1.0 - phase);
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	vec3 col = mix(water, sky.rgb * 0.8, fres * 0.6);
	col = mix(col, vec3(0.92, 0.96, 0.97), clamp(foam * 0.45 + bubble * 0.4, 0.0, 1.0));
	ALBEDO = vec3(0.0);
	EMISSION = col;
	ROUGHNESS = 0.06;
	SPECULAR = 0.6;
#ifdef REFRACT
	ALPHA = 1.0;
#else
	ALPHA = clamp(0.4 + fres * 0.55 + foam * 0.5 + bubble * 0.45, 0.0, 1.0);
#endif
}
"""

var main: Node
var guest: Node3D   # hot_tub_bather.gd
var guest2: Node3D  # hot_tub_guest.gd
var guest3: Node3D  # hot_tub_sitter.gd
var jets := true
var light_mode := 1
## Whether the guests (the bathers and the guest on the lip) are out. They start away and come
## out for everyone when someone presses GUESTS behind the bar; while away they're hidden and
## not posed, so they cost nothing.
var guests_on := false
## The Debug page (debug.gd): the see-through water even on the deck (no screen read), and the
## guests hidden on this headset.
var no_refract := false
var _debug_hidden := false

var _water: MeshInstance3D
var _water_mats: Array[ShaderMaterial] = []   # see-through, refracting
var _led_mat: StandardMaterial3D
var _light: OmniLight3D
var _hum: AudioStreamPlayer3D
var _jets_b: Button3D
var _lights_b: Button3D
var _guests_b: Button3D
var _guest_panel: Node3D   # the GUESTS button's mount, behind the bar
var _cover_in := 0.0   # when to look again whether the boxes cover the GUESTS button
var _t := 0.0


func setup(anchor: Array) -> void:
	position = anchor[0]
	rotation.y = anchor[1]
	_build()
	_apply()
	# Two guests relaxing on the benches (hot_tub_bather.gd, hot_tub_guest.gd) and one sitting on
	# the lip with her feet in (hot_tub_sitter.gd). A "noguest" file in user:// leaves them all
	# out, and "noguest1" to "noguest3" one each, to measure what they cost (docs/HANDOFF.md).
	if FileAccess.file_exists("user://noguest"):
		return
	if not FileAccess.file_exists("user://noguest1"):
		guest = HotTubBather.new()
		guest.main = main
		add_child(guest)
		guest.setup(seat_transform(GUEST_SEAT), self)
	if not FileAccess.file_exists("user://noguest2"):
		guest2 = HotTubGuest.new()
		guest2.main = main
		add_child(guest2)
		guest2.setup(seat_transform(GUEST2_SEAT), self)
	if not FileAccess.file_exists("user://noguest3"):
		guest3 = HotTubSitter.new()
		guest3.main = main
		add_child(guest3)
		guest3.setup(edge_transform(SITTER_A, SITTER_R), self)
	var all := [guest, guest2, guest3].filter(func(g: Node3D) -> bool: return g != null)
	for g: Node3D in all:
		g.buddies = all.filter(func(o: Node3D) -> bool: return o != g)
	_show_guests()


## The lip, for a guest resting her arms on it (world): a point on a ring of radius r about the
## middle at height y above the lip's top, at angle a (0 toward the stairs, positive toward +x).
func lip_point(a: float, r: float, y: float) -> Vector3:
	return global_transform * Vector3(r * sin(a), LIP_TOP + y, ZC + r * cos(a))


## A place to sit on the lip (world): origin on its top at angle a, radius r (as lip_point), -z
## facing the middle of the tub.
func edge_transform(a: float, r: float) -> Transform3D:
	var out := Vector3(sin(a), 0, cos(a))
	return global_transform * Transform3D(Basis.looking_at(-out), Vector3(0, LIP_TOP, ZC) + out * r)


## The angle of a world point about the middle (as lip_point uses).
func lip_angle(p: Vector3) -> float:
	var l := global_transform.affine_inverse() * p
	return atan2(l.x, l.z - ZC)


## The tub floor's height (world).
func floor_height() -> float:
	return (global_transform * Vector3(0, FLOOR_Y, 0)).y


## Where the swim-up bar's bartender stands (world), and her settings (see bartender.gd).
func bar_anchor() -> Array:
	return [global_transform * BAR_HOME, rotation.y]


func bar_config() -> Dictionary:
	var homes: Array = []
	for i in 6:
		homes.append(Vector3(0.7 - i * 0.28, 0.945, -0.45))
	return {"prefix": "bt2", "walk": Vector2(-0.6, 0.45), "serve": Vector2(0.66, 1.112),
		"customers": Vector2(0.85, 2.6), "drink_homes": homes, "layers": Kit.VIS_OUTDOOR | Kit.VIS_BAR_FILL,
		"order_button": true,
		# Her resting pose (set on the headset; see bartender.gd).
		"LOW_BACK": -1.0, "UP_BACK": -10.0, "HEAD_DOWN": 4.0, "SHOULDER_LIFT": -2.5,
		"SHOULDER_FWD": 6.0, "ARM_OUT": 0.04, "ARM_FWD": -0.18, "FORE_DOWN": 0.33,
		"FORE_IN": 0.07, "HAND_UP": 11.0, "HAND_IN": 35.0, "HAND_ROLL": 57.0}


# ---------------------------------------------------------------- shape

## Points on a circle of radius r about (0, ZC), from angle a0 to a1 (0 = toward +z, the
## front; positive toward +x).
static func _arc(r: float, a0: float, a1: float) -> PackedVector2Array:
	var n := maxi(2, ceili(absf(a1 - a0) / 0.08))
	var out := PackedVector2Array()
	for i in n + 1:
		var a := lerpf(a0, a1, float(i) / n)
		out.append(Vector2(r * sin(a), ZC + r * cos(a)))
	return out


## The angle on radius r where the circle crosses x (front side) or z (back side).
static func _at_x(r: float, x: float) -> float:
	return asin(x / r)


static func _at_z(r: float, z: float) -> float:
	return acos((z - ZC) / r)


## The same shape on the left (x mirrored).
static func _mx(poly: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in range(poly.size() - 1, -1, -1):
		out.append(Vector2(-poly[i].x, poly[i].y))
	return out


## The water's outline: the round sides of radius r, the straight back at zback, the stair
## alcove (|x| < xs) out to zfront.
static func _outline(r: float, xs: float, zback: float, zfront: float) -> PackedVector2Array:
	var p := PackedVector2Array([Vector2(-xs, zfront), Vector2(xs, zfront)])
	p.append_array(_arc(r, _at_x(r, xs), _at_z(r, zback)))
	p.append_array(_arc(r, -_at_z(r, zback), -_at_x(r, xs)))
	return p


# ---------------------------------------------------------------- building

## A box from corner a to corner b (local).
func _slab(a: Vector3, b: Vector3, m: Material, layer := 0) -> Node3D:
	var lo := Vector3(minf(a.x, b.x), minf(a.y, b.y), minf(a.z, b.z))
	var hi := Vector3(maxf(a.x, b.x), maxf(a.y, b.y), maxf(a.z, b.z))
	return Kit.add_box(self, hi - lo, (lo + hi) / 2.0, m, layer)


func _rslab(a: Vector3, b: Vector3, m: Material, radius := 0.02, layer := 0) -> Node3D:
	var lo := Vector3(minf(a.x, b.x), minf(a.y, b.y), minf(a.z, b.z))
	var hi := Vector3(maxf(a.x, b.x), maxf(a.y, b.y), maxf(a.z, b.z))
	return Kit.add_rbox(self, hi - lo, (lo + hi) / 2.0, m, radius, layer)


## A prism from a right-hand outline, and its mirror on the left.
func _pair(right: PackedVector2Array, y0: float, y1: float, m: Material, layer := 0) -> Array:
	return [Kit.add_prism(self, right, y0, y1, m, layer), Kit.add_prism(self, _mx(right), y0, y1, m, layer)]


func _build() -> void:
	var prev := Kit.vis_layers
	Kit.vis_layers = Kit.VIS_OUTDOOR
	var cedar := Kit.tmat(Color("9c5f37"), "planks", 1.2, 0.7)
	var lip_m := Kit.tmat(Color("8a5030"), "grain", 2.0, 0.55)
	var skirt := Kit.mat(Color("5e3a22"), 0.8)
	var acrylic := Kit.mat(Color(0.82, 0.91, 0.94), 0.3)
	var tile := Kit.tmat(Color(0.12, 0.35, 0.6), "tiles", 6.0, 0.3)
	var steel := Kit.mat(Color(0.97, 0.97, 0.98), 0.2, 0.95)   # polished steel, near white so it doesn't read dark
	var xs := STAIR_HALF
	var xso := STAIR_HALF + WALL   # outside of the stair alcove's side walls
	var zb := Z_BACK - WALL
	var zf := Z_FRONT + WALL
	var bottom := FLOOR_Y - 0.1
	var xbo := sqrt(RO * RO - pow(Z_BACK - ZC, 2.0))   # where the walls' outside meets the back
	var xbf := sqrt(RF * RF - pow(Z_BACK - ZC, 2.0))   # ... and the facing's
	var hole_x := RF + 0.05

	# Deck: boards round the tub and the bar's service pit, curving in to meet the tub's rounded
	# sides, with a skirt round the outside.
	var pieces: Array = [DECK]
	var stairwell := Rect2(DECK.position.x, PIT.position.y - WALL, PIT.position.x - WALL - DECK.position.x, COUNTER_Z.x - (PIT.position.y - WALL))
	for hole: Rect2 in [Rect2(-hole_x, COUNTER_Z.x, hole_x * 2.0, zf - COUNTER_Z.x), Rect2(PIT.position.x - WALL, PIT.position.y - WALL, PIT.size.x + WALL * 2.0, PIT.size.y + WALL), stairwell]:
		pieces = Kit.cut_rects(pieces, hole)
	for r: Rect2 in pieces:
		_slab(Vector3(r.position.x, GROUND - 0.05, r.position.y), Vector3(r.end.x, DECK_Y, r.end.y), cedar, Kit.LAYER_FURNITURE)
	var fill := PackedVector2Array([Vector2(hole_x, COUNTER_Z.x), Vector2(hole_x, zf), Vector2(xso + 0.04, zf)])
	fill.append_array(_arc(RF, _at_x(RF, xso + 0.04), _at_z(RF, Z_BACK)))
	fill.append(Vector2(xbf, COUNTER_Z.x))
	_pair(fill, GROUND - 0.05, DECK_Y, cedar, Kit.LAYER_FURNITURE)
	var d0 := DECK.position
	var d1 := DECK.end
	# (The left side's skirt stops either side of the steps down into the bar's pit.)
	for e: Array in [[Vector3(d0.x - 0.02, 0, d0.y - 0.02), Vector3(d1.x + 0.02, 0, d0.y + 0.02)], [Vector3(d0.x - 0.02, 0, d1.y - 0.02), Vector3(d1.x + 0.02, 0, d1.y + 0.02)],
			[Vector3(d0.x - 0.02, 0, d0.y), Vector3(d0.x + 0.02, 0, PIT_STEPS_Z.x + 0.002)],
			[Vector3(d0.x - 0.02, 0, PIT_STEPS_Z.y - 0.002), Vector3(d0.x + 0.02, 0, d1.y)], [Vector3(d1.x - 0.02, 0, d0.y), Vector3(d1.x + 0.02, 0, d1.y)]]:
		_slab((e[0] as Vector3) + Vector3(0, GROUND - 0.04, 0), (e[1] as Vector3) + Vector3(0, DECK_Y - 0.01, 0), skirt)

	# The tub: acrylic floor, round side walls, the stair alcove's walls, the back wall.
	_slab(Vector3(-RO, bottom, zb), Vector3(RO, FLOOR_Y, zf), acrylic)
	var wall := _arc(R, _at_x(R, xs), _at_z(R, Z_BACK))
	wall.append_array(_arc(RO, _at_z(RO, Z_BACK), _at_x(RO, xso)))
	wall.append(Vector2(xs, ZC + sqrt(RO * RO - xso * xso)))
	_pair(wall, bottom, RIM_Y, acrylic)
	var z_alcove := ZC + sqrt(R * R - xs * xs)   # where the stair alcove opens into the round part
	for s: float in [-1.0, 1.0]:
		_slab(Vector3(s * xs, bottom, z_alcove), Vector3(s * xso, RIM_Y, zf), acrylic)
	# The front wall holds the water in: step up onto it from the deck, then down the treads.
	_slab(Vector3(-xs, bottom, Z_FRONT), Vector3(xs, RIM_Y, zf), acrylic)
	_rslab(Vector3(-STEP_HALF, GROUND - 0.05, zf + 0.04), Vector3(STEP_HALF, STEP_TOP, STEP_Z), cedar, 0.02, Kit.LAYER_FURNITURE)
	_slab(Vector3(-xbo, bottom, zb), Vector3(xbo, COUNTER_TOP - 0.06, Z_BACK), acrylic)
	# Benches curving round the sides, so people sitting on them face each other: a stretch per
	# seat, each at its own height (SEAT_RAISE, less SEAT_SINK under a guest).
	var span := (BENCH_A.y - BENCH_A.x) / (SEATS / 2.0)
	for i in SEATS:
		var a1 := BENCH_A.y - span * (i / 2)
		var bench := _arc(BENCH_R, a1 - span, a1)
		bench.append_array(_arc(R + 0.02, a1, a1 - span))
		if i % 2 == 0:
			bench = _mx(bench)
		Kit.add_prism(self, bench, FLOOR_Y - 0.02, seat_height(i) - float(SEAT_SINK[i]), acrylic)
	# Stairs.
	for st: Array in STAIRS:
		var e: float = st[0]
		_rslab(Vector3(-xs, FLOOR_Y - 0.02, e), Vector3(xs, st[1], Z_FRONT), acrylic, 0.02)
	# A dark tile band at the waterline.
	var band := _arc(R - 0.004, _at_x(R - 0.004, xs - 0.004), _at_z(R - 0.004, Z_BACK + 0.004))
	band.append_array(_arc(R + 0.01, _at_z(R + 0.01, Z_BACK + 0.004), _at_x(R + 0.01, xs - 0.004)))
	_pair(band, WATER_Y - 0.07, WATER_Y + 0.05, tile)
	for s: float in [-1.0, 1.0]:
		_slab(Vector3(s * (xs - 0.004), WATER_Y - 0.07, z_alcove), Vector3(s * xs, WATER_Y + 0.05, Z_FRONT), tile)
	var xbi := sqrt(R * R - pow(Z_BACK - ZC, 2.0))
	_slab(Vector3(-xbi, WATER_Y - 0.07, Z_BACK), Vector3(xbi, WATER_Y + 0.05, Z_BACK + 0.004), tile)
	_slab(Vector3(-xs, WATER_Y - 0.07, Z_FRONT - 0.004), Vector3(xs, WATER_Y + 0.05, Z_FRONT), tile)

	# The lip: flat, solid cedar on top of the walls (things you put down stay put), and a cedar
	# facing above the deck outside.
	var lip := PackedVector2Array([Vector2(0, zf + 0.1), Vector2(0, Z_FRONT - 0.04), Vector2(xs, Z_FRONT - 0.04)])
	lip.append_array(_arc(R - 0.04, _at_x(R - 0.04, xs), _at_z(R - 0.04, Z_BACK)))
	lip.append_array(_arc(RL, _at_z(RL, Z_BACK), _at_x(RL, xso + 0.1)))
	lip.append(Vector2(xso + 0.1, zf + 0.1))
	_pair(lip, RIM_Y, LIP_TOP, lip_m, Kit.LAYER_FURNITURE)
	var facing := PackedVector2Array([Vector2(0, zf), Vector2(0, zf + 0.04), Vector2(xso + 0.04, zf + 0.04)])
	facing.append_array(_arc(RF, _at_x(RF, xso + 0.04), _at_z(RF, Z_BACK)))
	facing.append_array(PackedVector2Array([Vector2(xbf, zb), Vector2(xbo, zb)]))
	facing.append_array(_arc(RO, _at_z(RO, Z_BACK), _at_x(RO, xso)))
	facing.append(Vector2(xso, zf))
	_pair(facing, DECK_Y, RIM_Y, cedar)

	# Handrails down the stairs: one smooth bent tube each side, from a post on the deck past the
	# step, over the sill, down along the treads (0.9 m above their front edges) to the floor.
	for s: float in [-1.0, 1.0]:
		var x := s * (xs - 0.08)
		var post_z := STEP_Z + 0.12
		var slope: float = (STAIRS[0][1] - STAIRS[-1][1]) / (STAIRS[0][0] - STAIRS[-1][0])
		var over := func(z: float) -> float: return STAIRS[0][1] + 0.9 + (z - STAIRS[0][0]) * slope
		var foot_z: float = STAIRS[-1][0] - 0.1
		var path := PackedVector3Array([Vector3(x, DECK_Y, post_z), Vector3(x, 1.3, post_z), Vector3(x, 1.3, Z_FRONT - 0.1),
			Vector3(x, over.call(foot_z), foot_z), Vector3(x, FLOOR_Y, foot_z)])
		var rm := MeshInstance3D.new()
		rm.mesh = Kit.smooth_tube_mesh(path, 0.022, 0.16, 12)
		rm.material_override = steel
		rm.layers = Kit.vis_layers
		add_child(rm)
		for base: Vector3 in [Vector3(x, DECK_Y + 0.006, post_z), Vector3(x, FLOOR_Y + 0.006, foot_z)]:
			Kit.add_cylinder(self, 0.045, 0.012, base, steel, 0, -1.0, 16)
	# A few things on the deck.
	var towels := [Color("f4f1ea"), Color("3e8fb0"), Color("f2c14e")]
	for i in towels.size():
		Kit.add_rbox(self, Vector3(0.42, 0.07, 0.3), Vector3(-1.55, DECK_Y + 0.035 + i * 0.07, 2.5), Kit.tmat(towels[i], "fabric", 6.0, 1.0), 0.03, 0,
			Vector3(0, 0.15 * (i - 1), 0))

	# Jets in the round walls above the benches, LED strips along the bench fronts, a light below.
	var jets_tf: Array[Transform3D] = []
	for s: float in [-1.0, 1.0]:
		for a: float in [1.1, 1.55, 2.0]:
			var out := Vector3(s * sin(a), 0, cos(a))
			var b := Basis(Vector3.UP, atan2(out.x, out.z)) * Basis(Vector3.RIGHT, PI / 2)
			jets_tf.append(Transform3D(b, out * (R - 0.005) + Vector3(0, BENCH_Y + 0.22, ZC)))
	Kit.add_multimesh(self, Kit.cylinder_mesh(0.035, 0.02, 0.028, 12), jets_tf, Kit.mat(Color(0.85, 0.87, 0.9), 0.15, 0.95))
	_led_mat = StandardMaterial3D.new()
	_led_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var strip := _arc(BENCH_R - 0.006, BENCH_A.x + 0.04, BENCH_A.y - 0.04)
	strip.append_array(_arc(BENCH_R + 0.01, BENCH_A.y - 0.04, BENCH_A.x + 0.04))
	var led_y := (FLOOR_Y + BENCH_Y) / 2.0 + 0.08
	var leds: Array = _pair(strip, led_y - 0.0125, led_y + 0.0125, _led_mat)
	for led: MeshInstance3D in leds:
		led.layers = Kit.VIS_ALL
	_light = Kit.omni(self, Vector3(0, FLOOR_Y + 0.35, ZC), Color(0.2, 0.85, 1.0), 1.4, 3.2)

	# Water, shaped like the tub (reaching just into the walls).
	var water := MeshInstance3D.new()
	water.mesh = Kit.flat_mesh(_outline(R + 0.01, xs + 0.01, Z_BACK - 0.01, Z_FRONT), WATER_Y)
	for refract: bool in [false, true]:
		var sh := Shader.new()
		sh.code = WATER_SHADER.replace("shader_type spatial;", "shader_type spatial;\n#define REFRACT") if refract else WATER_SHADER
		var wm := ShaderMaterial.new()
		wm.shader = sh
		_water_mats.append(wm)
	water.material_override = _water_mats[0]
	water.layers = Kit.VIS_ALL
	add_child(water)
	_water = water
	# Balls and props settle just under the surface instead of sinking. (Players aren't stopped
	# by it: their body only collides with structure.)
	Kit.add_prism(self, _outline(R, xs, Z_BACK, Z_FRONT), WATER_Y - 0.3, WATER_Y - 0.08, null, Kit.LAYER_FURNITURE).visible = false
	# Steam drifting off the water.
	var steam := CPUParticles3D.new()
	steam.amount = 10
	steam.lifetime = 4.5
	steam.preprocess = 4.5
	steam.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	steam.emission_box_extents = Vector3(R - 0.4, 0.02, R - 0.4)
	steam.direction = Vector3.UP
	steam.spread = 12.0
	steam.initial_velocity_min = 0.1
	steam.initial_velocity_max = 0.22
	steam.gravity = Vector3(0.03, 0.015, 0.02)
	steam.scale_amount_min = 0.6
	steam.scale_amount_max = 1.0
	var grow := Curve.new()
	grow.add_point(Vector2(0.0, 0.5))
	grow.add_point(Vector2(1.0, 1.0))
	steam.scale_amount_curve = grow
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0))
	fade.set_color(1, Color(1, 1, 1, 0))
	fade.add_point(0.25, Color(1, 1, 1, 0.16))
	steam.color_ramp = fade
	var quad := QuadMesh.new()
	quad.size = Vector2(0.55, 0.55)
	steam.mesh = quad
	var sm := StandardMaterial3D.new()
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	sm.vertex_color_use_as_albedo = true
	sm.albedo_texture = Kit.soft_texture()
	sm.cull_mode = BaseMaterial3D.CULL_DISABLED
	steam.material_override = sm
	steam.position = Vector3(0, WATER_Y + 0.05, ZC)
	steam.layers = Kit.VIS_ALL
	steam.add_to_group("dbg_smoke")   # the Debug page's "Smoke, steam" switch (debug.gd)
	add_child(steam)

	_build_bar(cedar, lip_m, steel, xbo, xbf)

	# Control panel on a post at the front corner of the deck. The sign is fixed to the post's
	# front face (its back 2 mm off it), not through it: the post used to poke out of its front.
	var post := Vector3(1.6, 0, 2.5)
	Kit.add_rbox(self, Vector3(0.09, 1.05, 0.09), post + Vector3(0, DECK_Y + 0.52, 0), cedar, 0.015)
	var sign_z := 0.045 + 0.002 + 0.02
	Kit.add_rbox(self, Vector3(0.46, 0.36, 0.04), post + Vector3(0, DECK_Y + 1.12, sign_z), skirt, 0.015)
	var panel := Node3D.new()
	panel.position = post + Vector3(0, DECK_Y + 1.12, sign_z + 0.025)
	add_child(panel)
	Kit.add_label(panel, "HOT TUB", 0.06, Vector3(0, 0.12, 0.002), 0.0, Color(1.0, 0.9, 0.7))
	Kit.add_label(panel, "walk on in", 0.03, Vector3(0, 0.06, 0.002), 0.0, Color(0.95, 0.9, 0.8))
	_jets_b = Button3D.new("JETS", Vector2(0.19, 0.09), Color(0.2, 0.36, 0.55), _on_jets)
	_jets_b.position = Vector3(-0.105, -0.06, 0)
	panel.add_child(_jets_b)
	_lights_b = Button3D.new("LIGHTS", Vector2(0.19, 0.09), Color(0.42, 0.26, 0.55), _on_lights)
	_lights_b.position = Vector3(0.105, -0.06, 0)
	panel.add_child(_lights_b)
	# The bubbling sound while the jets run.
	_hum = AudioStreamPlayer3D.new()
	_hum.stream = _bubbling()
	_hum.volume_db = -6.0
	_hum.unit_size = 2.5
	_hum.max_distance = 14.0
	_hum.position = Vector3(0, WATER_Y, ZC)
	add_child(_hum)
	Kit.vis_layers = prev
	# One mesh per material: the Quest is limited by draw calls.
	var skip: Array = [water, panel, _guest_panel]
	skip.append_array(leds)
	Kit.merge_static(self, skip, func(_p: Vector3) -> String: return "tub")


## The swim-up bar: a stone-topped counter across the straight back of the tub, three stools
## under the water in front of it, and behind it a sunken service pit (the bartender's floor
## is level with the tub's, so the counter is bar height for her and chest height for you), a
## back bar where the drinks wait, a shelf of bottles and a sign.
func _build_bar(cedar: Material, lip_m: Material, steel: Material, xbo: float, xbf: float) -> void:
	var stone := Kit.tmat(Color("3b3633"), "plaster", 3.0, 0.3)
	var zb := Z_BACK - WALL
	# Counter (it's the lip on this side), and the cabinet under it on the pit side.
	_rslab(Vector3(-xbf - 0.1, COUNTER_TOP - 0.06, COUNTER_Z.x), Vector3(xbf + 0.1, COUNTER_TOP, COUNTER_Z.y), stone, 0.02, Kit.LAYER_FURNITURE)
	_slab(Vector3(-xbf, FLOOR_Y - 0.1, COUNTER_Z.x), Vector3(xbf, COUNTER_TOP - 0.06, zb), cedar)
	# Stools under the water.
	var seat := Kit.mat(Color("2fa6a0"), 0.4)
	var stool_z := Z_BACK + 0.42
	for x: float in [-0.45, 0.0, 0.45]:
		Kit.add_cylinder(self, 0.035, 0.55, Vector3(x, FLOOR_Y + 0.275, stool_z), steel, 0, -1.0, 10)
		Kit.add_cylinder(self, 0.17, 0.06, Vector3(x, FLOOR_Y + 0.55, stool_z), seat, 0, -1.0, 20)
		Kit.add_cylinder(self, 0.14, 0.02, Vector3(x, FLOOR_Y + 0.01, stool_z), steel, 0, -1.0, 16)
	# The pit: floor and walls in cedar. Props land on them (players have floor_drop).
	var p0 := PIT.position
	var p1 := PIT.end
	var x_in := DECK.position.x + 0.01   # the steps' outer end, just inside the deck's skirt
	_slab(Vector3(x_in, FLOOR_Y - 0.1, p0.y - WALL), Vector3(p1.x + WALL, FLOOR_Y, COUNTER_Z.x), cedar, Kit.LAYER_FURNITURE)
	_slab(Vector3(x_in, FLOOR_Y, p0.y - WALL), Vector3(p1.x + WALL, DECK_Y, p0.y), cedar, Kit.LAYER_FURNITURE)
	_slab(Vector3(p1.x, FLOOR_Y, p0.y), Vector3(p1.x + WALL, DECK_Y, COUNTER_Z.x), cedar, Kit.LAYER_FURNITURE)
	_build_pit_steps(cedar, lip_m, x_in)
	for t: Vector2 in TORCHES:
		_build_torch(Vector3(t.x, DECK_Y, t.y))
	# Back bar along the pit's back wall: the drinks wait on top (bartender.gd drink_homes).
	_rslab(Vector3(-0.9, FLOOR_Y, p0.y), Vector3(0.9, FLOOR_Y + 0.94, p0.y + 0.23), lip_m, 0.015, Kit.LAYER_FURNITURE)
	# A shelf of bottles on the deck behind the pit, a sign above, and a warm light over the bar.
	var shelf_z := p0.y - WALL - 0.13
	_rslab(Vector3(-1.0, DECK_Y, shelf_z - 0.12), Vector3(1.0, DECK_Y + 0.55, shelf_z + 0.12), cedar, 0.015)
	var bottles: Array[Transform3D] = []
	var bottle_c: Array = []
	var palette := [Color(0.25, 0.5, 0.2), Color(0.55, 0.3, 0.1), Color(0.85, 0.85, 0.9), Color(0.6, 0.15, 0.2), Color(0.2, 0.3, 0.6)]
	for i in 9:
		bottles.append(Transform3D(Basis.IDENTITY, Vector3(-0.8 + i * 0.2, DECK_Y + 0.55 + 0.14, shelf_z)))
		bottle_c.append(palette[i % palette.size()])
	Kit.add_multimesh(self, Kit.cylinder_mesh(0.04, 0.28, 0.015, 10), bottles, Kit.mm_mat(0.15), bottle_c)
	for s: float in [-1.0, 1.0]:
		Kit.add_rbox(self, Vector3(0.08, 1.9, 0.08), Vector3(s * 1.05, DECK_Y + 0.95, shelf_z), cedar, 0.015)
	Kit.add_rbox(self, Vector3(2.2, 0.34, 0.06), Vector3(0, DECK_Y + 1.85, shelf_z), Kit.mat(Color("5e3a22"), 0.7), 0.02)
	# The sign: "Tiki Tub" in bamboo lettering (Hanalei Fill), sunny yellow with a dark edge.
	var sign := Kit.add_label(self, "Tiki Tub", 0.26, Vector3(0, DECK_Y + 1.85, shelf_z + 0.035), 0.0, Color(1.0, 0.8, 0.3))
	sign.font = Kit.font("HanaleiFill-Regular.ttf")
	sign.outline_size = 10
	sign.outline_modulate = Color(0.16, 0.08, 0.03)
	Kit.omni(self, Vector3(0, DECK_Y + 1.6, BAR_HOME.z + 0.25), Color(1.0, 0.78, 0.5), 0.7, 3.5)
	# A warm fill under the counter's lip on her side, up into the bartender's face so it isn't
	# lit only from above at night. Lights cast no shadows here, so it would shine through the
	# counter onto the tub; it lights only her layer (VIS_BAR_FILL, from bar_config).
	var fill := Kit.omni(self, Vector3(0, COUNTER_TOP - 0.14, COUNTER_Z.x - 0.1), Color(1.0, 0.8, 0.6), 0.5, 1.6)
	fill.light_cull_mask = Kit.VIS_BAR_FILL
	# Nobody climbs into the pit: not across the counter from the tub, not in from the deck.
	# Nor over the sides of the steps down into it: only down them, from the lawn. You can jump
	# up onto the counter from the tub (its top is Kit.LAYER_STAND) and stand on it: the
	# blocker under the counter stops short of the body of someone up there (main's starts
	# 0.4 m over the feet), and a thin one along the pit side, as high as a jump, stops them
	# from walking off it into the pit.
	_slab(Vector3(-xbf - 0.1, COUNTER_TOP - 0.04, COUNTER_Z.x), Vector3(xbf + 0.1, COUNTER_TOP, COUNTER_Z.y), null, Kit.LAYER_STAND).visible = false
	for b: Array in [[Vector3(-xbf, -1.0, COUNTER_Z.x), Vector3(xbf, COUNTER_TOP + 0.4, Z_BACK)],
			[Vector3(-xbf - 0.1, -1.0, COUNTER_Z.x - 0.04), Vector3(xbf + 0.1, 2.5, COUNTER_Z.x)],
			[Vector3(DECK.position.x, -1.0, p0.y - WALL - 0.1), Vector3(p1.x + WALL, 2.5, p0.y)],
			[Vector3(DECK.position.x, -1.0, PIT_STEPS_Z.y), Vector3(p0.x, 2.5, COUNTER_Z.x)], [Vector3(p1.x - 0.05, -1.0, p0.y), Vector3(p1.x + WALL + 0.05, 2.5, COUNTER_Z.x)]]:
		_slab(b[0], b[1], null, Kit.LAYER_BLOCKER).visible = false
	# The GUESTS switch, on the back of the bottle shelf (facing the lawn behind the bar).
	_guest_panel = Node3D.new()
	_guest_panel.position = Vector3(0, DECK_Y + 0.3, shelf_z - 0.12 - 0.012)
	_guest_panel.rotation.y = PI
	add_child(_guest_panel)
	_guests_b = Button3D.new("GUESTS", Vector2(0.3, 0.11), Color(0.55, 0.32, 0.16), _on_guests)
	_guest_panel.add_child(_guests_b)


## The steps down into the bar's pit from the lawn (PIT_STEPS): solid treads (in the lip's darker
## wood, so they stand out from the deck), the stairwell's
## front wall (its back wall is the pit's, carried on) and a riser under the lawn's edge. (The
## steel guard rails that ran along both sides were taken out at the owner's request.)
func _build_pit_steps(cedar: Material, tread: Material, x_in: float) -> void:
	var z0: float = PIT_STEPS_Z.x
	var z1: float = PIT_STEPS_Z.y
	var x0: float = DECK.position.x
	# Each tread is a block from the top end down past the next one's top (so no two faces
	# meet in a plane), a hair narrower each time for the same reason.
	for i in PIT_STEPS.size():
		var top: float = PIT_STEPS[i][1]
		var inset := 0.002 * (i + 1)
		_slab(Vector3(x_in + 0.003, top - 0.2, z0 + inset), Vector3(PIT_STEPS[i][0], top, z1 - inset), tread, Kit.LAYER_FURNITURE)
	_slab(Vector3(x0, PIT_STEPS[0][1] - 0.19, z0 + 0.008), Vector3(x_in + 0.008, GROUND - 0.004, z1 - 0.008), cedar)   # under the lawn's edge
	# The front wall, between the steps and the deck by the tub (into the deck a little, its top
	# just below the deck's).
	_slab(Vector3(x_in, FLOOR_Y - 0.05, z1), Vector3(PIT.position.x, DECK_Y - 0.003, COUNTER_Z.x + 0.01), cedar, Kit.LAYER_FURNITURE)


## A tiki torch on the deck at p (local): a bamboo pole with darker joints, a bamboo cup and a
## flame. The pole and cup are merged with the rest of the tub (the dark parts in the deck
## skirt's material, so only the bamboo adds a draw call); the flame and its glow aren't.
func _build_torch(p: Vector3) -> void:
	var bamboo := Kit.tmat(Color("c9a66b"), "grain", 3.0, 0.6)
	var joint := Kit.mat(Color("5e3a22"), 0.8)   # the skirt's
	var straw := bamboo
	var h := 1.65
	Kit.add_cylinder(self, 0.06, 0.05, p + Vector3(0, 0.025, 0), joint, 0, 0.03, 12)   # the foot
	Kit.add_cylinder(self, 0.024, h, p + Vector3(0, h / 2.0 + 0.01, 0), bamboo, 0, 0.022, 10)
	for k in 5:
		Kit.add_cylinder(self, 0.028, 0.018, p + Vector3(0, 0.3 + k * 0.3, 0), joint, 0, -1.0, 10)
	var top := p + Vector3(0, h, 0)
	Kit.add_cylinder(self, 0.04, 0.2, top + Vector3(0, 0.08, 0), straw, 0, 0.08, 12)
	Kit.add_cylinder(self, 0.05, 0.05, top + Vector3(0, 0.2, 0), joint, 0, 0.045, 12)
	var at := Node3D.new()
	at.position = top + Vector3(0, 0.25, 0)
	add_child(at)
	Fire.small_flame(at, 0.9)
	Kit.add_sphere(self, 0.2, at.position + Vector3(0, 0.08, 0), Kit.halo_mat(Color(1.0, 0.6, 0.25), 0.45), 0, 12)


## Three seconds of looping bubbling: rumbling brown noise plus random little "blups".
static func _bubbling() -> AudioStreamWAV:
	var rate := 22050
	var n := rate * 3
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var brown := 0.0
	var lp := 0.0
	for i in n:
		brown = clampf(brown + rng.randf_range(-0.025, 0.025), -1.0, 1.0) * 0.997
		lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.1
		buf[i] = brown * 0.55 + lp * 0.3
	for b in 45:
		var start := rng.randi_range(0, n - 2500)
		var f := rng.randf_range(250.0, 850.0)
		var length := rng.randi_range(500, 2200)
		for k in length:
			var tt := float(k) / rate
			buf[start + k] += sin(TAU * f * tt * (1.0 + 3.0 * tt)) * sin(PI * k / length) * 0.22
	var data := PackedByteArray()
	data.resize(n * 2)
	var edge := 400
	for i in n:
		var env := minf(1.0, minf(float(i) / edge, float(n - 1 - i) / edge))
		data.encode_s16(i * 2, int(clampf(buf[i] * env, -1.0, 1.0) * 20000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.data = data
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_end = n
	return w


# ---------------------------------------------------------------- walking in

## How far your floor is moved at world point p (your body: main._base_floor adds it to the
## floor under you each tick, and jumps and falls land on it): 0 on the deck and lawn; up onto the
## step and the sill at the front, then down the treads one by one; the tub's floor once you're
## in. Stepping over the side drops you straight in. (The benches and stools are for sitting
## on, not standing: in a real chair you'd be on the tub floor with the water at your chest.)
func floor_drop(p: Vector3) -> float:
	var l := to_local(p)
	var ax := absf(l.x)
	var round_part := minf(R - Vector2(l.x, l.z - ZC).length(), l.z - Z_BACK)
	var alcove := minf(minf(STAIR_HALF - ax, Z_FRONT - l.z), l.z - ZC)
	var h := lerpf(GROUND, FLOOR_Y, smoothstep(-0.1, 0.1, maxf(round_part, alcove)))
	if l.z > ZC and ax < STEP_HALF + 0.1:
		# The way in, from the tub's floor up the treads, over the sill, down the step.
		var s := FLOOR_Y
		for i in range(STAIRS.size() - 1, -1, -1):
			var e: float = STAIRS[i][0]
			s = lerpf(s, STAIRS[i][1], smoothstep(e - 0.06, e + 0.06, l.z))
		s = lerpf(s, LIP_TOP, smoothstep(Z_FRONT - 0.08, Z_FRONT, l.z))
		s = lerpf(s, STEP_TOP, smoothstep(Z_FRONT + WALL + 0.06, Z_FRONT + WALL + 0.14, l.z))
		s = lerpf(s, GROUND, smoothstep(STEP_Z - 0.06, STEP_Z + 0.06, l.z))
		# The treads are as wide as the alcove; the sill and step a little wider.
		var half := lerpf(STAIR_HALF, STEP_HALF, smoothstep(Z_FRONT - 0.1, Z_FRONT, l.z))
		h = lerpf(h, s, 1.0 - smoothstep(half - 0.05, half + 0.08, ax))
	# The steps down from the lawn into the bar's pit, and the pit's floor.
	var steps_in := minf(minf(l.z - PIT_STEPS_Z.x, PIT_STEPS_Z.y - l.z), PIT.position.x - l.x)
	var pit_in := minf(minf(l.x - PIT.position.x, PIT.end.x - l.x), minf(l.z - PIT.position.y, COUNTER_Z.x - l.z))
	var w := smoothstep(-0.05, 0.05, maxf(steps_in, pit_in))
	if w > 0.0:
		var s := GROUND
		var edge := DECK.position.x
		for t: Array in PIT_STEPS:
			s = lerpf(s, t[1], smoothstep(edge - 0.04, edge + 0.04, l.x))
			edge = t[0]
		s = lerpf(s, FLOOR_Y, smoothstep(edge - 0.04, edge + 0.04, l.x))
		h = lerpf(h, s, w)
	return h - GROUND


## A spot on a bench for a character to sit (i of SEATS: even on the left, odd on the right,
## back to front): origin on the seat's front edge, -z facing the middle of the tub.
func seat_transform(i: int) -> Transform3D:
	var s := -1.0 if i % 2 == 0 else 1.0
	var a := lerpf(BENCH_A.y, BENCH_A.x, (float(i / 2) + 0.5) / (SEATS / 2.0))
	var out := Vector3(s * sin(a), 0, cos(a))
	var pos := out * (BENCH_R + 0.12) + Vector3(0, seat_height(i), ZC)
	return global_transform * Transform3D(Basis.looking_at(-out), pos)


## The top of seat i's stretch of bench (local).
static func seat_height(i: int) -> float:
	return BENCH_Y + float(SEAT_RAISE[i])


## Where the beers on the lip start (world): standing on it, halfway across, at BEERS' angles.
## main adds them as props ("beer"), so they can be picked up, drunk from and put down anywhere.
func beer_homes() -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	for a: float in BEERS:
		var r := (R - 0.04 + RL) / 2.0
		out.append(global_transform * Transform3D(Basis.IDENTITY, Vector3(r * sin(a), LIP_TOP + 0.002, ZC + r * cos(a))))
	return out


## Where the cardboard boxes behind the bar start (world), and each one's size: main adds them as
## props ("box"). They hide the GUESTS button until someone moves them.
func box_homes() -> Array:
	var out := []
	for b: Array in BOXES:
		var size: Vector3 = b[2]
		var base: float = DECK_Y + (float(b[4]) if b.size() > 4 else 0.0)
		out.append([global_transform * Transform3D(Basis(Vector3.UP, b[3]), Vector3(b[0], base + size.y / 2.0 + 0.002, b[1])), size])
	return out


func keg_homes() -> Array:
	var out := []
	for k: Array in KEGS:
		out.append(global_transform * Transform3D(Basis(Vector3.UP, k[3]), Vector3(k[0], float(k[2]) + 0.002, k[1])))
	return out


## Whether a box is in front of the GUESTS button: while one is, the button can't be pointed at
## or pressed (the lasers only see buttons, so they'd find it through the boxes otherwise).
func _guests_covered() -> bool:
	if main == null or not main.modules.has("pr"):
		return false
	for b: Node3D in main.modules["pr"].props_of("box"):
		if not b.visible:
			continue
		var l := to_local(b.global_position)
		var shelf_back := PIT.position.y - WALL - 0.25
		if absf(l.x) < 0.42 and l.z < shelf_back + 0.02 and l.z > shelf_back - 0.4 and l.y < DECK_Y + 0.75:
			return true
	return false


# ---------------------------------------------------------------- buttons and effects

func _on_jets() -> void:
	jets = not jets
	_apply()
	main.send(_set_msg())


func _on_lights() -> void:
	light_mode = (light_mode + 1) % LIGHTS.size()
	_apply()
	main.send(_set_msg())


func _on_guests() -> void:
	set_guests(not guests_on)
	main.send(_set_msg())


## Brings the guests out (on) or sends them away, here only (_on_guests also tells the others).
func set_guests(on: bool) -> void:
	guests_on = on
	_apply()


func _set_msg() -> Dictionary:
	return {"t": "ht_set", "j": jets, "l": light_mode, "g": guests_on}


func _apply() -> void:
	_water_param("jets", 1.0 if jets else 0.0)
	_water_param("centre", global_transform * Vector3(0, 0, ZC))
	_water_param("glow_on", 0.0 if light_mode == 0 else 1.0)
	_light.visible = light_mode != 0
	if light_mode != 3:
		_set_glow(LIGHTS[light_mode][1])
	if is_inside_tree():
		if jets and not _hum.playing:
			_hum.play()
		elif not jets:
			_hum.stop()
	_show_guests()
	_refresh_buttons()


## Shows or hides the guests (guests_on, unless the Debug page hides them here); hidden ones
## aren't posed either.
func _show_guests() -> void:
	var show := guests_on and not _debug_hidden
	for g: Node3D in [guest, guest2, guest3]:
		if g:
			g.visible = show
			g.process_mode = Node.PROCESS_MODE_INHERIT if show else Node.PROCESS_MODE_DISABLED


## The Debug page's "Multiplayer" switch (debug.gd): hides them on this headset only, whatever
## guests_on says (which stays shared).
func set_debug_hidden(hide: bool) -> void:
	_debug_hidden = hide
	_show_guests()


func _water_param(n: String, v: Variant) -> void:
	for wm in _water_mats:
		wm.set_shader_parameter(n, v)


func _set_glow(c: Color) -> void:
	_water_param("glow", c)
	_light.light_color = c
	_led_mat.albedo_color = c if light_mode != 0 else Color(0.25, 0.27, 0.3)


func _refresh_buttons() -> void:
	if _jets_b == null:
		return
	_jets_b.set_text("JETS %s" % ("ON" if jets else "OFF"))
	_jets_b.active = jets
	_lights_b.set_text(LIGHTS[light_mode][0])
	_lights_b.active = light_mode != 0
	_guests_b.set_text("GUESTS %s" % ("ON" if guests_on else "OFF"))
	_guests_b.active = guests_on


func _ready() -> void:
	if jets and _hum and not _hum.playing:
		_hum.play()


func _process(delta: float) -> void:
	_t += delta
	_cover_in -= delta
	if _cover_in <= 0.0 and _guests_b:
		_cover_in = 0.25
		var layer := 0 if _guests_covered() or not _guests_b.is_visible_in_tree() else Kit.LAYER_UI
		if _guests_b.collision_layer != layer:
			_guests_b.collision_layer = layer
	if light_mode == 3:
		_set_glow(Color.from_hsv(fmod(_t * 0.07, 1.0), 0.75, 1.0))
	# Refracting water only while this headset's head is over the tub's deck (see WATER_SHADER):
	# it changes as you step up, not as you get in.
	if main and main.camera:
		var wm := _water_mats[1] if head_on_deck(main.camera.global_position) and not no_refract else _water_mats[0]
		if _water.material_override != wm:
			_water.material_override = wm


## Where the menu's Travel > Hot Tub puts you: on the deck at the foot of the steps, facing the
## tub. [position (world), yaw]
func travel_spot() -> Array:
	return [global_transform * Vector3(0, 0, Z_FRONT + 0.9), rotation.y]


## Whether a point (a head) is over the deck the tub sits in (its stairwell and the bar's pit
## included), and a little past.
func head_on_deck(p: Vector3) -> bool:
	var l := to_local(p)
	return DECK.grow(0.1).has_point(Vector2(l.x, l.z))


## Whether a point (a head) is over the water, inside the tub's walls.
func head_over_water(p: Vector3) -> bool:
	var l := to_local(p)
	if absf(l.x) < STAIR_HALF and l.z > ZC and l.z < Z_FRONT:
		return true
	return Vector2(l.x, l.z - ZC).length() < R and l.z > Z_BACK


# ---------------------------------------------------------------- network

func handle(msg: Dictionary, _from: int) -> void:
	match str(msg.get("t", "")):
		"ht_set", "ht_full":
			jets = bool(msg.get("j", jets))
			light_mode = clampi(int(msg.get("l", light_mode)), 0, LIGHTS.size() - 1)
			guests_on = bool(msg.get("g", guests_on))
			_apply()


func full_state() -> Dictionary:
	return {"t": "ht_full", "j": jets, "l": light_mode, "g": guests_on}


func on_identity_changed(_old_id: int, _new_id: int) -> void:
	pass


func on_peer_left(_slot: int) -> void:
	pass
