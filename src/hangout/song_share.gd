extends Node
## Sends my own songs (their MP3 bytes, straight from the Quest's storage) to my friends through
## the relay, CHUNK bytes at a time, and puts my friends' songs back together, so everyone hears
## a song that's only on one headset. A friend's song is kept in memory only (the last few),
## never written to storage.
##
## A piece is a binary message: [sender slot, KIND, song hash (u32), song size (u32), offset
## (u32), bytes...]. Voice packets are kind 1. Pieces go out at up to `rate` bytes a second and
## only while the socket's send buffer is nearly empty, so voice chat isn't held up behind them.

signal song_ready(key: String)

const KIND := 2
const HEAD := 14
const CHUNK := 16384
const MAX_BUFFERED := 65536
## Bigger songs aren't sent (everyone else sees that only the owner can hear them).
const MAX_SHARE := 40 * 1024 * 1024
## Friends' songs kept in memory, besides the ones on now and up next.
const KEEP := 3
## A song arriving that hasn't had a piece for this long is dropped (it's asked for again).
const STALL_MS := 6000

var main: Node
var rate := 768.0 * 1024.0
var _out: Array = []      # sending: [hash, bytes, offset]
var _sent := {}           # hash -> the room (friends' slots) it was sent to
var _budget := 0.0
var _in := {}             # key -> {parts: pieces so far, got: their bytes, n: size, t: msec of the last piece}
var _done := {}           # key -> PackedByteArray
var _order: Array = []    # keys in _done, oldest first


## A friend's song, by owner slot and song hash.
static func key_of(owner: int, h: int) -> String:
	return "%d:%d" % [owner, h]


## Sends one of my songs to the room, unless it's on its way or the room already has it.
## first: ahead of the others being sent. again: even if the room has it (someone lost it).
func send(h: int, bytes: PackedByteArray, first := false, again := false) -> void:
	if bytes.is_empty() or bytes.size() > MAX_SHARE or main == null or not main.has_friends():
		return
	for i in _out.size():
		if _out[i][0] == h:
			if first and i > 0:
				_out.push_front(_out.pop_at(i))
			return
	if not again and _sent.get(h, "") == _room():
		return
	if first:
		_out.push_front([h, bytes, 0])
	else:
		_out.append([h, bytes, 0])


## Whether a song of mine still needs sending (so the caller can skip reading its file).
func wants(h: int) -> bool:
	if main == null or not main.has_friends():
		return false
	for o: Array in _out:
		if o[0] == h:
			return false
	return _sent.get(h, "") != _room()


func has_song(key: String) -> bool:
	return _done.has(key)


func get_song(key: String) -> PackedByteArray:
	if _done.has(key):
		_order.erase(key)
		_order.append(key)
	return _done.get(key, PackedByteArray())


func receiving(key: String) -> bool:
	return _in.has(key)


## How much of a friend's song has arrived, 0..1.
func progress(key: String) -> float:
	if _done.has(key):
		return 1.0
	if not _in.has(key):
		return 0.0
	return float(_in[key].got) / maxf(float(_in[key].n), 1.0)


## Forgets friends' songs, except the ones in `keep`, down to KEEP of the others.
func prune(keep: Array) -> void:
	var others := _order.filter(func(k: String) -> bool: return not k in keep)
	while others.size() > KEEP:
		var k: String = others.pop_front()
		_order.erase(k)
		_done.erase(k)


## Drops what was coming from a friend who left.
func forget_slot(slot: int) -> void:
	for k: String in _in.keys():
		if k.begins_with("%d:" % slot):
			_in.erase(k)


## The room changed (my slot did): everything goes to the room again when asked.
func reset() -> void:
	_out.clear()
	_sent.clear()
	_in.clear()


## A piece of a friend's song.
func receive(data: PackedByteArray) -> void:
	if data.size() <= HEAD or data[1] != KIND:
		return
	var h := data.decode_u32(2)
	var n := data.decode_u32(6)
	var off := data.decode_u32(10)
	var key := key_of(int(data[0]), h)
	if _done.has(key) or n > MAX_SHARE:
		return
	if off == 0:
		_in[key] = {"parts": [], "got": 0, "n": n, "t": 0}
	if not _in.has(key):
		return
	var r: Dictionary = _in[key]
	if off != int(r.got) or int(r.n) != n:
		_in.erase(key)   # a piece went missing: it's asked for again
		return
	var piece := data.slice(HEAD)
	(r.parts as Array).append(piece)
	r.got = int(r.got) + piece.size()
	r.t = Time.get_ticks_msec()
	if int(r.got) >= n:
		_in.erase(key)
		var b := PackedByteArray()
		for p: PackedByteArray in r.parts:
			b.append_array(p)
		_done[key] = b
		_order.append(key)
		song_ready.emit(key)


func _process(delta: float) -> void:
	var now := Time.get_ticks_msec()
	for k: String in _in.keys():
		if int(_in[k].t) > 0 and now - int(_in[k].t) > STALL_MS:
			_in.erase(k)
	if _out.is_empty():
		_budget = 0.0
		return
	if main == null or not main.has_friends() or not main.net.is_open():
		_out.clear()
		return
	_budget = minf(_budget + rate * delta, CHUNK * 4.0)
	while not _out.is_empty() and _budget > 0.0 and main.net.buffered() < MAX_BUFFERED:
		var o: Array = _out[0]
		var bytes: PackedByteArray = o[1]
		var off: int = o[2]
		var piece := bytes.slice(off, off + CHUNK)
		var pkt := PackedByteArray()
		pkt.resize(HEAD)
		pkt[0] = clampi(main.my_slot, 0, 255)
		pkt[1] = KIND
		pkt.encode_u32(2, int(o[0]))
		pkt.encode_u32(6, bytes.size())
		pkt.encode_u32(10, off)
		pkt.append_array(piece)
		if not main.net.send_bytes(pkt):
			break
		_budget -= pkt.size()
		o[2] = off + piece.size()
		if int(o[2]) >= bytes.size():
			_sent[int(o[0])] = _room()
			_out.pop_front()


## Who's in the room now, as text (a song sent to an older room is sent again when asked).
func _room() -> String:
	var s: Array = main.avatars.keys()
	s.sort()
	return str(s)
