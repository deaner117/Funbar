extends RefCounted
## My own songs: the MP3s in the Quest's Music folder and the folders inside it (up to
## MAX_SONGS), with the title, artist and album from their ID3 tags. Files without tags are
## named from the file and its folders ("Artist/Album/01 - Title.mp3"). The tags are kept in
## user://music_index.json, so the next start only reads the files that are new or changed.
## Also pulls the cover picture out of a song's bytes. Everything here can run on a worker
## thread (no nodes).

const MAX_SONGS := 3000
const MAX_DEPTH := 6
const CACHE := "user://music_index.json"


## The songs under `dirs`, sorted by artist, album and title. Each is a Dictionary:
## p (path), h (the path's hash, the song's id), n (bytes), ti, ar, al (title, artist, album),
## s (lowercase text to search), k (sort key).
static func scan(dirs: Array) -> Array:
	var cache := {}
	var txt := FileAccess.get_file_as_string(CACHE)
	if txt != "":
		var c: Variant = JSON.parse_string(txt)
		if c is Dictionary:
			cache = c
	var found: Array = []   # [path, folders under the root]
	for d: String in dirs:
		if d != "" and DirAccess.dir_exists_absolute(d):
			_walk(d, PackedStringArray(), found)
	var songs: Array = []
	var fresh := {}
	var changed := false
	var track_no := RegEx.create_from_string("^\\s*\\d{1,3}([-.]\\d{1,3})?\\s*[-._)]?\\s+")
	for f: Array in found:
		var p: String = f[0]
		var mt := FileAccess.get_modified_time(p)
		var row: Variant = cache.get(p)
		if not (row is Array and (row as Array).size() == 5 and int(row[0]) == mt):
			var t := read_tags(p)
			row = [mt, t.n, t.ti, t.ar, t.al]
			changed = true
		fresh[p] = row
		songs.append(_song(p, row, f[1], track_no))
	if changed or fresh.size() != cache.size():
		var out := FileAccess.open(CACHE, FileAccess.WRITE)
		if out:
			out.store_string(JSON.stringify(fresh))
	songs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.k < b.k)
	return songs


static func _walk(d: String, folders: PackedStringArray, out: Array) -> void:
	var files := DirAccess.get_files_at(d)
	files.sort()
	for f: String in files:
		if out.size() >= MAX_SONGS:
			return
		if f.get_extension().to_lower() == "mp3" and not f.begins_with("."):
			out.append([d.path_join(f), folders])
	if folders.size() >= MAX_DEPTH:
		return
	var subs := DirAccess.get_directories_at(d)
	subs.sort()
	for s: String in subs:
		if out.size() >= MAX_SONGS:
			return
		if not s.begins_with("."):
			var deeper := folders.duplicate()
			deeper.append(s)
			_walk(d.path_join(s), deeper, out)


## A song from its cached tags, filling gaps from the file name and its folders
## (Artist/Album/01 - Title.mp3, or "Artist - Title.mp3").
static func _song(p: String, row: Array, folders: PackedStringArray, track_no: RegEx) -> Dictionary:
	var ti := str(row[2])
	var ar := str(row[3])
	var al := str(row[4])
	var base := track_no.sub(p.get_file().get_basename(), "").strip_edges()
	if base == "":
		base = p.get_file().get_basename()
	var parts := base.split(" - ", false, 1)
	if ti == "":
		ti = parts[1].strip_edges() if parts.size() == 2 else base
	if ar == "":
		if parts.size() == 2:
			ar = parts[0].strip_edges()
		elif folders.size() >= 2:
			ar = folders[folders.size() - 2]
	if al == "" and folders.size() >= 1:
		al = folders[folders.size() - 1]
	return {"p": p, "h": p.hash(), "n": int(row[1]), "ti": ti, "ar": ar, "al": al,
		"s": ("%s %s %s" % [ti, ar, al]).to_lower(), "k": ("%s\t%s\t%s" % [ar, al, ti]).to_lower()}


## Title, artist and album from a file's ID3v2 tag (2.2, 2.3 or 2.4), else its ID3v1 tag; and
## its size. Reads only the tag's text frames (seeking past pictures).
static func read_tags(p: String) -> Dictionary:
	var out := {"n": 0, "ti": "", "ar": "", "al": "", "aa": ""}
	var f := FileAccess.open(p, FileAccess.READ)
	if f == null:
		return out
	out.n = f.get_length()
	var head := f.get_buffer(10)
	if head.size() == 10 and head[0] == 0x49 and head[1] == 0x44 and head[2] == 0x33:
		var ver: int = head[3]
		var end := 10 + _syncsafe(head, 6)
		var pos := 10
		if head[5] & 0x40 and ver >= 3:
			f.seek(10)
			var eh := f.get_buffer(4)
			pos += _syncsafe(eh, 0) if ver == 4 else _be32(eh, 0) + 4
		var idlen := 3 if ver == 2 else 4
		var hlen := 6 if ver == 2 else 10
		while pos + hlen <= end and (out.ti == "" or out.ar == "" or out.al == ""):
			f.seek(pos)
			var fh := f.get_buffer(hlen)
			if fh.size() < hlen or fh[0] == 0:
				break
			var fs := _frame_size(fh, ver)
			if fs <= 0 or pos + hlen + fs > end:
				break
			var key := ""
			match fh.slice(0, idlen).get_string_from_ascii():
				"TIT2", "TT2":
					key = "ti"
				"TPE1", "TP1":
					key = "ar"
				"TALB", "TAL":
					key = "al"
				"TPE2", "TP2":
					key = "aa"
			if key != "" and fs < 4096:
				out[key] = text(f.get_buffer(fs))
			pos += hlen + fs
	if (out.ti == "" or out.ar == "" or out.al == "") and out.n > 128:
		f.seek(out.n - 128)
		var t := f.get_buffer(128)
		if t.size() == 128 and t[0] == 0x54 and t[1] == 0x41 and t[2] == 0x47:
			for kv: Array in [["ti", 3], ["ar", 33], ["al", 63]]:
				if out[kv[0]] == "":
					out[kv[0]] = _latin1(_until_zero(t.slice(kv[1], kv[1] + 30))).strip_edges()
	if out.ar == "":
		out.ar = out.aa
	return out


## The cover picture (JPEG or PNG bytes) in a song's ID3v2 tag: the front cover if it's
## marked, else the first picture. Empty when there's none.
static func cover_bytes(b: PackedByteArray) -> PackedByteArray:
	if b.size() < 10 or b[0] != 0x49 or b[1] != 0x44 or b[2] != 0x33:
		return PackedByteArray()
	var ver: int = b[3]
	var end := mini(10 + _syncsafe(b, 6), b.size())
	var pos := 10
	if b[5] & 0x40 and ver >= 3:
		pos += _syncsafe(b, 10) if ver == 4 else _be32(b, 10) + 4
	var idlen := 3 if ver == 2 else 4
	var hlen := 6 if ver == 2 else 10
	var first := PackedByteArray()
	while pos + hlen <= end:
		var fh := b.slice(pos, pos + hlen)
		if fh[0] == 0:
			break
		var fs := _frame_size(fh, ver)
		if fs <= 0 or pos + hlen + fs > end:
			break
		var id := fh.slice(0, idlen).get_string_from_ascii()
		if id == "APIC" or id == "PIC":
			var body := b.slice(pos + hlen, pos + hlen + fs)
			var enc: int = body[0]
			var i := 4 if id == "PIC" else body.find(0, 1) + 1   # past the format / MIME type
			if i > 0 and i < body.size():
				var kind: int = body[i]
				i += 1
				# The description, ended by a zero (two in UTF-16).
				if enc == 1 or enc == 2:
					while i + 1 < body.size() and not (body[i] == 0 and body[i + 1] == 0):
						i += 2
					i += 2
				else:
					var z := body.find(0, i)
					i = z + 1 if z >= 0 else body.size()
				if i < body.size():
					var pic := body.slice(i)
					if kind == 3:
						return pic
					if first.is_empty():
						first = pic
		pos += hlen + fs
	return first


## A text frame's value (its first, if it holds several).
static func text(body: PackedByteArray) -> String:
	if body.size() < 2:
		return ""
	var enc: int = body[0]
	var d := body.slice(1)
	match enc:
		1, 2:
			var le := enc == 1
			if d.size() >= 2 and d[0] == 0xFF and d[1] == 0xFE:
				le = true
				d = d.slice(2)
			elif d.size() >= 2 and d[0] == 0xFE and d[1] == 0xFF:
				le = false
				d = d.slice(2)
			var n := 0
			while n + 1 < d.size() and not (d[n] == 0 and d[n + 1] == 0):
				n += 2
			d = d.slice(0, n)
			if not le:
				for i in range(0, d.size() - 1, 2):
					var x: int = d[i]
					d[i] = d[i + 1]
					d[i + 1] = x
			return d.get_string_from_utf16().strip_edges()
		3:
			return _until_zero(d).get_string_from_utf8().strip_edges()
		_:
			return _latin1(_until_zero(d)).strip_edges()


static func _until_zero(d: PackedByteArray) -> PackedByteArray:
	var z := d.find(0)
	return d if z < 0 else d.slice(0, z)


static func _latin1(d: PackedByteArray) -> String:
	var u := PackedByteArray()
	for c: int in d:
		if c < 0x80:
			u.append(c)
		else:
			u.append(0xC0 | (c >> 6))
			u.append(0x80 | (c & 0x3F))
	return u.get_string_from_utf8()


static func _frame_size(fh: PackedByteArray, ver: int) -> int:
	if ver == 2:
		return (fh[3] << 16) | (fh[4] << 8) | fh[5]
	if ver == 4:
		return _syncsafe(fh, 4)
	return _be32(fh, 4)


static func _syncsafe(b: PackedByteArray, i: int) -> int:
	return ((b[i] & 0x7F) << 21) | ((b[i + 1] & 0x7F) << 14) | ((b[i + 2] & 0x7F) << 7) | (b[i + 3] & 0x7F)


static func _be32(b: PackedByteArray, i: int) -> int:
	return (b[i] << 24) | (b[i + 1] << 16) | (b[i + 2] << 8) | b[i + 3]
