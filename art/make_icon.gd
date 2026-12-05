extends SceneTree
## Draws the app icon: a white marble Greek arched doorway (columns, arch with keystone, pediment,
## steps) glowing warm inside, on a twilight-blue sky, with "S&D" across it in Cinzel (the
## facade's font). Writes art/icon.png (the project and launcher icon) and the two layers of the
## Android adaptive icon, art/icon_foreground.png and art/icon_background.png. Run from the repo
## root (it needs a window to render, so not --headless):
##   tools\Godot_v4.7.2-stable_win64_console.exe --xr-mode off --path . -s art/make_icon.gd

const SIZE := 1024
const SKY_TOP := Color("0b1a3a")
const SKY_BOTTOM := Color("2d5fa8")
const MARBLE := Color("f6f1e7")
const MARBLE_SHADE := Color("d8cdb8")
const MARBLE_LINE := Color("a8987c")
const GLOW_TOP := Color("f2a541")
const GLOW_BOTTOM := Color("ffeec2")
const INK := Color("0e2147")
## Half the doorway's opening, in drawing units (the full icon draws 1 unit to the pixel).
const W := 150.0
## The arch's spring line (the top of the columns), relative to the drawing's centre.
const SPRING := -80.0
## How far the doorway's drawing reaches above and below its centre point: the composition is
## centred on the canvas by the middle of these.
const TOP := -430.0
const BOTTOM := 334.0

var _font: FontVariation
var _halo: ImageTexture


func _init() -> void:
	_go.call_deferred()


func _go() -> void:
	_font = FontVariation.new()
	_font.base_font = load("res://fonts/Cinzel.ttf")
	_font.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): 800}
	# A round warm glow, fading out smoothly to its edge.
	var img := Image.create(256, 256, false, Image.FORMAT_RGBA8)
	for y in 256:
		for x in 256:
			var d := minf(Vector2(x - 127.5, y - 127.5).length() / 128.0, 1.0)
			img.set_pixel(x, y, Color(1.0, 0.8, 0.45, 0.4 * pow(1.0 - d, 2.0)))
	_halo = ImageTexture.create_from_image(img)
	await _render("icon.png", true, true, 1.0)
	# The adaptive foreground is masked to as little as a circle 61% of its width across, so the
	# doorway is drawn smaller to fit inside it.
	await _render("icon_foreground.png", false, true, 0.6)
	await _render("icon_background.png", true, false, 1.0)
	quit()


func _render(file: String, sky: bool, door: bool, k: float) -> void:
	var vp := SubViewport.new()
	vp.size = Vector2i(SIZE, SIZE)
	vp.disable_3d = true
	vp.transparent_bg = not sky
	vp.msaa_2d = Viewport.MSAA_8X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var n := Node2D.new()
	vp.add_child(n)
	n.draw.connect(func() -> void: _paint(n, sky, door, k))
	root.add_child(vp)
	for i in 3:
		await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	img.save_png(ProjectSettings.globalize_path("res://art/" + file))
	print("wrote art/", file)
	vp.queue_free()


func _paint(n: Node2D, sky: bool, door: bool, k: float) -> void:
	var s := float(SIZE)
	if sky:
		n.draw_polygon(PackedVector2Array([Vector2(0, 0), Vector2(s, 0), Vector2(s, s), Vector2(0, s)]),
			PackedColorArray([SKY_TOP, SKY_TOP, SKY_BOTTOM, SKY_BOTTOM]))
		var rng := RandomNumberGenerator.new()
		rng.seed = 69420
		for i in 22:
			var p := Vector2(rng.randf() * s, rng.randf() * s * 0.45)
			n.draw_circle(p, rng.randf_range(2.0, 4.5), Color(1, 1, 1, rng.randf_range(0.35, 0.8)))
	if not door:
		return
	var c := Vector2(s / 2.0, s / 2.0 - (TOP + BOTTOM) / 2.0 * k)
	var at := func(x: float, y: float) -> Vector2: return c + Vector2(x, y) * k
	# A soft warm halo behind the doorway.
	var hr := 500.0 * k
	n.draw_texture_rect(_halo, Rect2(at.call(0.0, -20.0) - Vector2(hr, hr), Vector2(hr, hr) * 2.0), false)
	# Steps.
	_block(n, at, -330, 300, 660, 34)
	_block(n, at, -290, 266, 580, 34)
	# The wall the doorway is set in, from the beam down to the top step.
	_block(n, at, -270, SPRING - W - 64.0 - 10.0, 540, 266.0 - (SPRING - W - 64.0 - 10.0), MARBLE_SHADE.lerp(MARBLE, 0.5))
	# The glowing opening: a rectangle with a round top.
	var hole := PackedVector2Array()
	var cols := PackedColorArray()
	for i in 33:
		var a := PI + PI * i / 32.0
		hole.append(at.call(cos(a) * W, SPRING + sin(a) * W))
		cols.append(GLOW_TOP)
	hole.append(at.call(W, 266.0))
	cols.append(GLOW_BOTTOM)
	hole.append(at.call(-W, 266.0))
	cols.append(GLOW_BOTTOM)
	n.draw_polygon(hole, cols)
	# Columns: base, fluted shaft, capital.
	for sx: float in [-1.0, 1.0]:
		var x0 := W + 6.0 if sx > 0.0 else -W - 6.0 - 52.0
		_block(n, at, x0, -58, 52, 308, MARBLE)
		for f in 3:
			var fx := x0 + 13.0 + f * 13.0
			n.draw_line(at.call(fx, -50.0), at.call(fx, 242.0), MARBLE_SHADE, 4.0 * k, true)
		_block(n, at, x0 - 10.0, 246, 72, 20)
		_block(n, at, x0 - 12.0, SPRING, 76, 22)
	# The arch over them, with its voussoir joints and a keystone.
	var r0 := W
	var r1 := W + 64.0
	var ring := PackedVector2Array()
	for i in 33:
		var a := PI + PI * i / 32.0
		ring.append(at.call(cos(a) * r1, SPRING + sin(a) * r1))
	for i in 33:
		var a := TAU - PI * i / 32.0
		ring.append(at.call(cos(a) * r0, SPRING + sin(a) * r0))
	n.draw_colored_polygon(ring, MARBLE)
	for i in range(1, 9):
		var a := PI + PI * i / 9.0
		n.draw_line(at.call(cos(a) * r0, SPRING + sin(a) * r0), at.call(cos(a) * r1, SPRING + sin(a) * r1),
			MARBLE_SHADE, 3.5 * k, true)
	ring.append(ring[0])
	n.draw_polyline(ring, MARBLE_LINE, 4.0 * k, true)
	var ka := 0.14
	var key := PackedVector2Array()
	for p: Array in [[r0 - 8.0, -ka * 0.8], [r1 + 16.0, -ka], [r1 + 16.0, ka], [r0 - 8.0, ka * 0.8]]:
		var a: float = -PI / 2.0 + float(p[1])
		key.append(at.call(cos(a) * float(p[0]), SPRING + sin(a) * float(p[0])))
	n.draw_colored_polygon(key, MARBLE_SHADE.lerp(MARBLE, 0.4))
	key.append(key[0])
	n.draw_polyline(key, MARBLE_LINE, 4.0 * k, true)
	# Entablature and pediment above.
	var beam_y := SPRING - r1 - 36.0
	_block(n, at, -270, beam_y, 540, 26)
	_block(n, at, -292, beam_y - 22.0, 584, 22)
	var ped := PackedVector2Array([at.call(-292.0, beam_y - 22.0), at.call(0.0, TOP), at.call(292.0, beam_y - 22.0)])
	n.draw_colored_polygon(ped, MARBLE)
	var inner := PackedVector2Array([at.call(-230.0, beam_y - 30.0), at.call(0.0, TOP + 34.0), at.call(230.0, beam_y - 30.0)])
	n.draw_colored_polygon(inner, MARBLE_SHADE.lerp(MARBLE, 0.3))
	ped.append(ped[0])
	n.draw_polyline(ped, MARBLE_LINE, 4.0 * k, true)
	# S&D across the doorway: white, outlined dark so it reads on the marble and the glow alike.
	var size := int(250.0 * k)
	var base := at.call(0.0, 195.0) as Vector2
	var shadow := Vector2(6, 8) * k
	n.draw_string_outline(_font, Vector2(0, base.y) + shadow, "S&D", HORIZONTAL_ALIGNMENT_CENTER, s, size,
		int(30.0 * k), Color(0, 0, 0, 0.35))
	n.draw_string_outline(_font, Vector2(0, base.y), "S&D", HORIZONTAL_ALIGNMENT_CENTER, s, size,
		int(22.0 * k), INK)
	n.draw_string(_font, Vector2(0, base.y), "S&D", HORIZONTAL_ALIGNMENT_CENTER, s, size, Color.WHITE)


## A marble block at (x, y) of size w by h (drawing units, through at), with a dark edge.
func _block(n: Node2D, at: Callable, x: float, y: float, w: float, h: float, col := MARBLE) -> void:
	var pts := PackedVector2Array([at.call(x, y), at.call(x + w, y), at.call(x + w, y + h), at.call(x, y + h)])
	n.draw_colored_polygon(pts, col)
	pts.append(pts[0])
	var k := (at.call(1.0, 0.0) as Vector2).x - (at.call(0.0, 0.0) as Vector2).x
	n.draw_polyline(pts, MARBLE_LINE, 4.0 * k, true)
