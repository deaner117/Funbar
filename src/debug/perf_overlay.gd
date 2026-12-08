extends Node3D
## The performance monitor (Debug page): a small readout locked to your head, lower left, with
## the frame rate, the render resolution, the draw calls and the CPU and GPU frame times, and a
## graph of the frame rate and resolution over the last 10 seconds.
##
## Kept out of its own way: it samples 4 times a second, and it's two draw calls (the panel, one
## quad whose texture the graph is drawn into, and one label), both small. The GPU time comes
## from the viewport's render-time measuring, turned on only while the monitor is.
##
## Resolution: the XR render target (per eye, OpenXR's recommended size times its multiplier,
## from XRServer.primary_interface.get_render_target_size()) and the viewport's
## scaling_3d_scale, which the 3D is drawn at a fraction of. "eff" is the two together. On the
## desktop the target is the window.
##
## Meta's dynamic resolution ("dynres on"/"off", the Meta plugin's project setting) is not in
## those numbers: with it on, the Quest's runtime recommends a smaller or bigger size from moment
## to moment and the plugin draws into that part of the same target, which Godot doesn't let
## scripts read. The headset logs it instead: .\vrstats.ps1 on the PC shows its SF (scale) each
## second. The GPU time here still shows its effect. local.env DYNAMIC_RESOLUTION=off builds
## without it.

const Kit := preload("res://src/core/kit.gd")
const DYNRES_SETTING := "xr/openxr/extensions/meta/dynamic_resolution"

const HZ := 4.0
const SECONDS := 10.0
const N := int(HZ * SECONDS)   # samples in the graph
const PX := Vector2i(200, 104)   # the panel's texture: the text's space at the top, the graph below
const GRAPH_TOP := 46            # graph rows: GRAPH_TOP .. PX.y - 3
const FPS_TOP := 120.0           # the graph's frame-rate scale: 0 .. this
const SIZE := Vector2(0.28, 0.1456)   # metres, at DIST in front of the eyes
const DIST := 0.8
const BG := Color(0.04, 0.05, 0.07)
const FPS_C := Color(0.35, 1.0, 0.45)
const RES_C := Color(0.35, 0.75, 1.0)
const GUIDE_C := Color(0.25, 0.27, 0.32)

var main: Node
var fps := 0.0
var target := Vector2i.ZERO
var scale_3d := 1.0
var _fps_hist := PackedFloat32Array()
var _res_hist := PackedFloat32Array()   # effective pixels per eye, as a share of the first sample
var _res0 := 0.0
var _frames := 0
var _t0 := 0
var _img: Image
var _tex: ImageTexture
var _label: Label3D


func _ready() -> void:
	_img = Image.create(PX.x, PX.y, false, Image.FORMAT_RGBA8)
	_img.fill(BG)
	_tex = ImageTexture.create_from_image(_img)
	var quad := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = SIZE
	quad.mesh = qm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_texture = _tex
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	# Drawn after the world and over it, even with a wall closer than it.
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.no_depth_test = true
	m.render_priority = 20
	m.disable_receive_shadows = true
	quad.material_override = m
	quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	quad.layers = Kit.VIS_ALL
	add_child(quad)
	_label = Kit.label("measuring...", 0.0155, Color(0.92, 0.94, 1.0))
	_label.no_depth_test = true
	_label.render_priority = 21
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_label.position = Vector3(-SIZE.x / 2.0 + 0.008, SIZE.y / 2.0 - 0.006, 0.001)
	_label.layers = Kit.VIS_ALL
	add_child(_label)
	# Lower left of the view, tilted a little toward the eyes.
	position = Vector3(-0.24, -0.2, -DIST)
	rotation = Vector3(-0.24, 0.29, 0.0)
	set_on(visible)


## Shows it and starts measuring, or hides it and stops.
func set_on(on: bool) -> void:
	visible = on
	process_mode = Node.PROCESS_MODE_INHERIT if on else Node.PROCESS_MODE_DISABLED
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), on)
	_frames = 0
	_t0 = Time.get_ticks_usec()
	if on:
		# A fresh graph: the old one would join across the time it was off.
		_fps_hist.clear()
		_res_hist.clear()
		_label.text = "measuring..."
		_draw_graph()


## Whether this build lets the Quest scale the resolution itself (Meta's dynamic resolution: the
## plugin's setting, on unless local.env's DYNAMIC_RESOLUTION=off turned it off for the build).
static func dynamic_resolution() -> bool:
	return bool(ProjectSettings.get_setting(DYNRES_SETTING, false))


## The XR render target per eye (the window on the desktop).
func render_target() -> Vector2i:
	var xri := XRServer.primary_interface
	if main and main.xr and xri:
		return Vector2i(xri.get_render_target_size())
	return Vector2i(get_viewport().get_visible_rect().size)


func _process(_delta: float) -> void:
	_frames += 1
	if Time.get_ticks_usec() - _t0 >= 1000000.0 / HZ:
		_sample()


func _sample() -> void:
	var now := Time.get_ticks_usec()
	var dt := (now - _t0) / 1000000.0
	if _frames > 0 and dt > 0.0:
		fps = _frames / dt
	_frames = 0
	_t0 = now
	target = render_target()
	scale_3d = get_viewport().scaling_3d_scale
	var eff := Vector2(target) * scale_3d
	var pixels := eff.x * eff.y
	if _res0 <= 0.0 and pixels > 0.0:
		_res0 = pixels
	_fps_hist.append(fps)
	_res_hist.append(pixels / _res0 if _res0 > 0.0 else 1.0)
	while _fps_hist.size() > N:
		_fps_hist.remove_at(0)
		_res_hist.remove_at(0)
	var vp := get_viewport().get_viewport_rid()
	var cpu := RenderingServer.viewport_get_measured_render_time_cpu(vp) + RenderingServer.get_frame_setup_time_cpu()
	var gpu := RenderingServer.viewport_get_measured_render_time_gpu(vp)
	var calls := int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	_label.text = "%.0f fps  %.1f ms   %d draws\nCPU %.1f  GPU %.1f ms   dynres %s\n%dx%d x%.2f = %dx%d" % [
		fps, 1000.0 / maxf(fps, 0.1), calls, cpu, gpu, "on" if dynamic_resolution() else "off",
		target.x, target.y, scale_3d, roundi(eff.x), roundi(eff.y)]
	_draw_graph()


func _draw_graph() -> void:
	_img.fill(BG)
	var bottom := PX.y - 3
	var h := bottom - GRAPH_TOP
	# Guides at 90 and 60 fps (and 100% resolution, which is the 100 fps line's height).
	for f: float in [90.0, 60.0]:
		var y := bottom - roundi(f / FPS_TOP * h)
		for x in range(2, PX.x - 2, 2):
			_img.set_pixel(x, y, GUIDE_C)
	for x in range(2, PX.x - 2):
		_img.set_pixel(x, bottom + 1, GUIDE_C)
	_plot(_res_hist, 100.0, RES_C, bottom, h)
	_plot(_fps_hist, 1.0, FPS_C, bottom, h)
	_tex.update(_img)


## A line through the samples, the newest at the right; value * k on the FPS_TOP scale.
func _plot(hist: PackedFloat32Array, k: float, c: Color, bottom: int, h: int) -> void:
	var step := float(PX.x - 6) / (N - 1)
	var x0 := 3.0 + (N - hist.size()) * step
	var prev := Vector2i(-1, -1)
	for i in hist.size():
		var y := bottom - roundi(clampf(hist[i] * k / FPS_TOP, 0.0, 1.0) * h)
		var p := Vector2i(roundi(x0 + i * step), y)
		if prev.x >= 0:
			_line(prev, p, c)
		else:
			_img.set_pixelv(p, c)
		prev = p


func _line(a: Vector2i, b: Vector2i, c: Color) -> void:
	var n := maxi(absi(b.x - a.x), absi(b.y - a.y))
	for i in n + 1:
		var p := Vector2(a).lerp(Vector2(b), float(i) / maxf(n, 1))
		_img.set_pixel(roundi(p.x), roundi(p.y), c)
		_img.set_pixel(roundi(p.x), mini(roundi(p.y) + 1, PX.y - 1), c)
