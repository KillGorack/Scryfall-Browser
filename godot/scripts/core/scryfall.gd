extends Node
## Scryfall API + card images. Rules followed (https://scryfall.com/docs/api): an accurate User-Agent and
## Accept header, API calls spaced >= 100 ms apart, images shown whole and cached on disk so each is
## fetched once.
##
##   var data: Dictionary = await Scryfall.get_json(url)        # {"object": "error", "details": ...} on failure
##   var tex: Texture2D = await Scryfall.texture(url, fast)     # null if it could not be had
##   var path: String = await Scryfall.fetch(url)               # the file on disk ("" on failure)

const API := "https://api.scryfall.com"
const SPACING_MS := 110
const DOWNLOADERS := 4
const CACHE := "user://cache"

var user_agent := ""
var _next_slot := 0
var _queue: Array[ImageJob] = []
var _jobs := {}                 # url -> ImageJob (queued or downloading)
var _busy := 0
var _textures := {}             # url -> Texture2D (memory cache)
var _old_cache := ""            # the Python app's cache, read only


class ImageJob:
	signal finished(path: String)
	var url := ""
	var fast := false


func _ready() -> void:
	user_agent = "%s/%s (Godot)" % [Settings.APP_NAME, Settings.version()]
	DirAccess.make_dir_recursive_absolute(CACHE)
	_old_cache = Settings.python_dir().path_join("cache")


# ------------------------------------------------------------------ API
func search_url(query: String, order := "name") -> String:
	return "%s/cards/search?q=%s&order=%s&unique=cards" % [API, query.uri_encode(), order]


func get_json(url: String) -> Dictionary:
	return await _call(url, HTTPClient.METHOD_GET, "")


func post_json(url: String, body: Dictionary) -> Dictionary:
	return await _call(url, HTTPClient.METHOD_POST, JSON.stringify(body))


func _call(url: String, method: int, body: String) -> Dictionary:
	var now := Time.get_ticks_msec()
	var slot := maxi(now, _next_slot)
	_next_slot = slot + SPACING_MS
	if slot > now:
		await get_tree().create_timer((slot - now) / 1000.0).timeout
	var http := HTTPRequest.new()
	http.use_threads = true
	http.timeout = 30.0
	add_child(http)
	var headers := PackedStringArray(["User-Agent: " + user_agent, "Accept: application/json;q=0.9,*/*;q=0.8"])
	if method == HTTPClient.METHOD_POST:
		headers.append("Content-Type: application/json")
	var err := http.request(url, headers, method, body)
	if err != OK:
		http.queue_free()
		return {"object": "error", "details": "Can't reach Scryfall (error %d)" % err}
	var res: Array = await http.request_completed       # [result, code, headers, body]
	http.queue_free()
	if res[0] != HTTPRequest.RESULT_SUCCESS:
		return {"object": "error", "details": "Can't reach Scryfall (%s)" % _result_text(res[0])}
	var parsed: Variant = JSON.parse_string((res[3] as PackedByteArray).get_string_from_utf8())
	if parsed is Dictionary:
		return parsed       # Scryfall's own error objects carry "details"
	return {"object": "error", "details": "HTTP %d" % res[1]}


static func _result_text(r: int) -> String:
	match r:
		HTTPRequest.RESULT_CANT_RESOLVE: return "no DNS"
		HTTPRequest.RESULT_CANT_CONNECT: return "can't connect"
		HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR: return "TLS"
		HTTPRequest.RESULT_TIMEOUT: return "timed out"
	return "network error %d" % r


# ------------------------------------------------------------------ card helpers
## Each face of the card with its own images (single-faced cards give one).
func faces(card: Dictionary) -> Array:
	if card.get("image_uris"):
		return [card]
	var out := []
	for f in card.get("card_faces", []):
		if f is Dictionary and f.get("image_uris"):
			out.append(f)
	return out if out else [card]


func image_url(face: Dictionary, size: String) -> String:
	var uris: Variant = face.get("image_uris")
	return str(uris.get(size, "")) if uris is Dictionary else ""


# ------------------------------------------------------------------ images
## Cache file name, the same scheme as the Python app: the URL path with "/" -> "_".
static func cache_name(url: String) -> String:
	var path := url.split("?")[0]
	var host_end := path.find("/", path.find("//") + 2)
	return path.substr(host_end).trim_prefix("/").replace("/", "_")


## A copy already on disk (ours, or the Python app's), or "".
func cached_path(url: String) -> String:
	var file_name := cache_name(url)
	for p in [CACHE.path_join(file_name), _old_cache.path_join(file_name)]:
		if FileAccess.file_exists(p):
			return p
	return ""


## The file for this image, downloading it if needed. `fast` jumps the queue (the big picture, print).
func fetch(url: String, fast := false) -> String:
	if url.is_empty():
		return ""
	var have := cached_path(url)
	if have:
		return have
	var job: ImageJob = _jobs.get(url)
	if job == null:
		job = ImageJob.new()
		job.url = url
		job.fast = fast
		_jobs[url] = job
		if fast:
			_queue.push_front(job)
		else:
			_queue.push_back(job)
		_pump.call_deferred()
	elif fast and _queue.has(job):
		job.fast = true
		_queue.erase(job)
		_queue.push_front(job)
	return await job.finished


## Drop thumbnail downloads that have not started (a new search replaced the grid). Their callers get "".
func cancel_queued() -> void:
	var dropped := _queue.filter(func(j): return not j.fast)
	_queue = _queue.filter(func(j): return j.fast)
	for job in dropped:
		_jobs.erase(job.url)
		job.finished.emit("")


func texture(url: String, fast := false) -> Texture2D:
	if _textures.has(url):
		return _textures[url]
	var path := await fetch(url, fast)
	if path.is_empty():
		return null
	if _textures.has(url):      # another caller finished it meanwhile
		return _textures[url]
	var img := Image.load_from_file(ProjectSettings.globalize_path(path))
	if img == null or img.is_empty():
		return null
	var tex := ImageTexture.create_from_image(img)
	_textures[url] = tex
	return tex


func _pump() -> void:
	while _busy < DOWNLOADERS and not _queue.is_empty():
		_download(_queue.pop_front())


func _download(job: ImageJob) -> void:
	_busy += 1
	var dest := CACHE.path_join(cache_name(job.url))
	var http := HTTPRequest.new()
	http.use_threads = true
	http.timeout = 30.0
	http.download_file = dest + ".part"
	add_child(http)
	var ok := false
	if http.request(job.url, PackedStringArray(["User-Agent: " + user_agent, "Accept: image/*,*/*;q=0.8"])) == OK:
		var res: Array = await http.request_completed
		ok = res[0] == HTTPRequest.RESULT_SUCCESS and res[1] == 200
	http.queue_free()
	if ok and DirAccess.rename_absolute(dest + ".part", dest) == OK:
		pass
	else:
		ok = false
		DirAccess.remove_absolute(dest + ".part")
	_busy -= 1
	_jobs.erase(job.url)
	job.finished.emit(dest if ok else "")
	_pump()
