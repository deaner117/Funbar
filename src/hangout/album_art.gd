extends Node
## The album art of the song on now, on one texture that the jukebox's screen and the menu's
## Songs page both show. It's the picture inside the song's own file, or else one looked up on
## the iTunes Search API by artist and title (kept in user://art, and so are misses, so each
## song is looked up once), or else a plain record. Pictures are decoded on a worker thread.
##
## The texture keeps one size and format (SIZE square, RGBA8, mipmaps) and is changed with
## update(), so its materials never change (see Kit.safe_lighting).

const MusicLibrary := preload("res://src/hangout/music_library.gd")

const SIZE := 256
const DIR := "user://art"
const SEARCH := "https://itunes.apple.com/search?media=music&entity=song&limit=1&term="

var texture: ImageTexture
## Look pictures up on the internet when the song has none.
var online := true
## What's showing: "none", "file", "cache" or "online", and the picture (the test reads them).
var source := "none"
var image: Image

var _serial := 0
var _search: HTTPRequest
var _fetch: HTTPRequest
var _want := {}      # the song being looked up: {key, serial}
var _blank: Image
var _tasks: Array[int] = []   # worker tasks, waited for when done (Godot needs every one waited)
var _strip := RegEx.create_from_string("\\s*[\\(\\[][^\\)\\]]*[\\)\\]]")


func _init() -> void:
	_blank = _make_blank()
	texture = ImageTexture.create_from_image(_blank)


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	_search = HTTPRequest.new()
	_search.timeout = 8.0
	_search.request_completed.connect(_on_search)
	add_child(_search)
	_fetch = HTTPRequest.new()
	_fetch.timeout = 10.0
	_fetch.request_completed.connect(_on_fetch)
	add_child(_fetch)


## Shows the art for a song: from `bytes` (the song's file) if it has a picture, else the cache
## or the internet. Empty bytes: the song isn't here (yet), so only the cache or the internet.
func show_song(title: String, artist: String, bytes := PackedByteArray()) -> void:
	_serial += 1
	_cancel()
	var key := ("%s|%s" % [artist.strip_edges(), title.strip_edges()]).to_lower().md5_text()
	_run(_find.bind(bytes, key, _serial, title, artist))


## The plain record (nothing playing).
func clear() -> void:
	_serial += 1
	_cancel()
	source = "none"
	image = _blank
	texture.update(_blank)


func _run(task: Callable) -> void:
	_tasks.append(WorkerThreadPool.add_task(task))


func _process(_delta: float) -> void:
	for i in range(_tasks.size() - 1, -1, -1):
		if WorkerThreadPool.is_task_completed(_tasks[i]):
			WorkerThreadPool.wait_for_task_completion(_tasks[i])
			_tasks.remove_at(i)


func _exit_tree() -> void:
	for t in _tasks:
		WorkerThreadPool.wait_for_task_completion(t)
	_tasks.clear()


func _cancel() -> void:
	if _search:
		_search.cancel_request()
		_fetch.cancel_request()
	_want = {}


# Worker thread: the song's own picture, else the cache.
func _find(bytes: PackedByteArray, key: String, serial: int, title: String, artist: String) -> void:
	var img: Image = null
	var from := "none"
	if not bytes.is_empty():
		img = _decode(MusicLibrary.cover_bytes(bytes))
		from = "file"
	if img == null:
		var path := "%s/%s.png" % [DIR, key]
		if FileAccess.file_exists(path):
			img = Image.load_from_file(path)
			if img:
				img = _fit(img)
				from = "cache"
		elif not FileAccess.file_exists("%s/%s.none" % [DIR, key]):
			_lookup.call_deferred(key, serial, title, artist)
	_apply.call_deferred(img, serial, from if img else "none")


func _apply(img: Image, serial: int, from: String) -> void:
	if serial != _serial:
		return
	source = from
	image = img if img else _blank
	texture.update(image)


func _lookup(key: String, serial: int, title: String, artist: String) -> void:
	if serial != _serial or not online or title.strip_edges() == "":
		return
	var term := _strip.sub("%s %s" % [artist, title], "", true).strip_edges()
	_want = {"key": key, "serial": serial}
	if _search.request(SEARCH + term.uri_encode()) != OK:
		_want = {}


func _on_search(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if _want.is_empty() or int(_want.serial) != _serial:
		return
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		_want = {}
		return   # offline or refused: try again next time the song plays
	var data: Variant = JSON.parse_string(body.get_string_from_utf8())
	var url := ""
	if data is Dictionary and (data.get("results", []) as Array).size() > 0:
		url = str((data.results[0] as Dictionary).get("artworkUrl100", ""))
	if url == "":
		# No match: remember, so it isn't looked up again.
		FileAccess.open("%s/%s.none" % [DIR, _want.key], FileAccess.WRITE)
		_want = {}
		return
	if _fetch.request(url.replace("100x100bb", "600x600bb")) != OK:
		_want = {}


func _on_fetch(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if _want.is_empty() or int(_want.serial) != _serial:
		return
	var key: String = _want.key
	var serial: int = _want.serial
	_want = {}
	if result == HTTPRequest.RESULT_SUCCESS and code == 200:
		_run(_store.bind(body, key, serial))


# Worker thread: decode a downloaded picture, keep it in the cache and show it.
func _store(body: PackedByteArray, key: String, serial: int) -> void:
	var img := _decode(body)
	if img:
		img.save_png("%s/%s.png" % [DIR, key])
	_apply.call_deferred(img, serial, "online" if img else "none")


## A JPEG / PNG / WebP picture, cropped square and fitted to the texture (null if it isn't one).
static func _decode(pic: PackedByteArray) -> Image:
	if pic.size() < 8:
		return null
	var img := Image.new()
	var err := ERR_FILE_UNRECOGNIZED
	if pic[0] == 0xFF and pic[1] == 0xD8:
		err = img.load_jpg_from_buffer(pic)
	elif pic[0] == 0x89 and pic[1] == 0x50:
		err = img.load_png_from_buffer(pic)
	elif pic[0] == 0x52 and pic[1] == 0x49:
		err = img.load_webp_from_buffer(pic)
	if err != OK or img.is_empty():
		return null
	return _fit(img)


static func _fit(img: Image) -> Image:
	if img.is_compressed():
		img.decompress()
	img.clear_mipmaps()
	var s := mini(img.get_width(), img.get_height())
	if img.get_width() != img.get_height():
		img = img.get_region(Rect2i((img.get_width() - s) / 2, (img.get_height() - s) / 2, s, s))
	img.convert(Image.FORMAT_RGBA8)
	img.resize(SIZE, SIZE, Image.INTERPOLATE_CUBIC)
	img.generate_mipmaps()
	return img


## A black record on a dark blue sleeve.
static func _make_blank() -> Image:
	var img := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	var c := Vector2(SIZE, SIZE) * 0.5
	for y in SIZE:
		for x in SIZE:
			var r := Vector2(x + 0.5, y + 0.5).distance_to(c) / (SIZE * 0.5)
			var col := Color(0.12, 0.14, 0.22).lerp(Color(0.2, 0.22, 0.34), float(y) / SIZE)
			if r < 0.86:
				var groove := 0.06 + 0.03 * sin(r * 140.0)
				col = Color(groove, groove, groove + 0.01)
			if r < 0.3:
				col = Color(0.75, 0.18, 0.2)
			if r < 0.035:
				col = Color(0.05, 0.05, 0.05)
			img.set_pixel(x, y, col)
	img.generate_mipmaps()
	return img
