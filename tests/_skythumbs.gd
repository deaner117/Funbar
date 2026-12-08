extends SceneTree
## Makes models/skies/thumbs.jpg, the sky panel's thumbnails (sky.gd): one 384x240 cell per sky
## in SKIES order, 3 x 3, each a crop of that sky's --shots view with its name under it.
## First render the views (not headless), then run this (not headless either: it draws the names):
##   tools\Godot_v4.7.2-stable_win64_console.exe --xr-mode off --path . --resolution 1280x720 -- --solo --shots=<abs dir> --only=sky_0,sky_1,...,sky_8
##   tools\Godot_v4.7.2-stable_win64_console.exe --xr-mode off --path . -s tests/_skythumbs.gd -- <abs dir>

const Skies := preload("res://src/house/sky.gd")
const CELL := Vector2i(384, 240)
const BAND := 52   # the name strip along the bottom of a cell

func _init() -> void:
	_make.call_deferred()


func _make() -> void:
	var dir: String = OS.get_cmdline_user_args()[0]
	var vp := SubViewport.new()
	vp.size = CELL * 3
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var bg := ColorRect.new()
	bg.color = Color(0.08, 0.1, 0.14)
	bg.size = Vector2(vp.size)
	vp.add_child(bg)
	for i in Skies.SKIES.size():
		var img := Image.load_from_file("%s/sky_%d.png" % [dir, i])
		var h := CELL.y - BAND
		var crop := img.get_region(Rect2i(0, 10, img.get_width(), img.get_width() * h / CELL.x))
		crop.resize(CELL.x, h, Image.INTERPOLATE_LANCZOS)
		var at := Vector2((i % 3) * CELL.x, (i / 3) * CELL.y)
		var tr := TextureRect.new()
		tr.texture = ImageTexture.create_from_image(crop)
		tr.position = at
		vp.add_child(tr)
		var l := Label.new()
		l.text = Skies.SKIES[i]["name"]
		l.add_theme_font_size_override("font_size", 34)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		l.position = at + Vector2(0, h)
		l.size = Vector2(CELL.x, BAND)
		vp.add_child(l)
	for k in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	var out := vp.get_texture().get_image()
	print(out.save_jpg(ProjectSettings.globalize_path(Skies.THUMBS), 0.9))
	quit()
