extends SceneTree
# Compares two folders of screenshots (e.g. --shots with and without --nocull). For each PNG
# in both, prints the share of pixels that differ by more than a threshold and saves a diff
# image (changed pixels in red). Water, fire and moving targets always differ a little.
# Usage: godot --headless --xr-mode off --path . -s tests/_imgdiff.gd -- <dir a> <dir b> <out dir>
# (--xr-mode off on every PC run, or Windows pops up an OpenXR alert)

func _initialize() -> void:
	var a: String = OS.get_cmdline_user_args()[0]
	var b: String = OS.get_cmdline_user_args()[1]
	var out: String = OS.get_cmdline_user_args()[2]
	DirAccess.make_dir_recursive_absolute(out)
	for f in DirAccess.get_files_at(a):
		if not f.ends_with(".png") or not FileAccess.file_exists(b + "/" + f):
			continue
		var ia := Image.load_from_file(a + "/" + f)
		var ib := Image.load_from_file(b + "/" + f)
		var d := Image.create(ia.get_width(), ia.get_height(), false, Image.FORMAT_RGB8)
		var changed := 0
		for y in ia.get_height():
			for x in ia.get_width():
				var ca := ia.get_pixel(x, y)
				var cb := ib.get_pixel(x, y)
				var g := ca.get_luminance() * 0.35
				if absf(ca.r - cb.r) + absf(ca.g - cb.g) + absf(ca.b - cb.b) > 0.15:
					changed += 1
					d.set_pixel(x, y, Color(1, 0, 0))
				else:
					d.set_pixel(x, y, Color(g, g, g))
		print("%6.2f%%  %s" % [100.0 * changed / (ia.get_width() * ia.get_height()), f])
		d.save_png(out + "/" + f)
	quit()
