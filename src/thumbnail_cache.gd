#! namespace AssetBrowser class ThumbnailCache
extends Node

## Image thumbnails for files on disk. Images are decoded and shrunk on WorkerThreadPool threads;
## textures are made on the main thread and announced with thumbnail_ready. Entries are keyed by
## path and checked against the file's modified time, so edited files refresh.

signal thumbnail_ready(path:String, texture:Texture2D)

const MAX_ENTRIES = 4000
const MAX_CONCURRENT = 4
## Bigger files keep their type icon: decoding them costs more than a thumbnail is worth.
const MAX_SOURCE_BYTES = 64 * 1024 * 1024

## Longest side, in pixels. Change it before requesting; existing entries keep their size.
var thumb_size:int = 64

var _cache:Dictionary = {} # path -> [mtime, Texture2D]
var _failed:Dictionary = {} # path -> mtime
var _queue:PackedStringArray = []
var _queued:Dictionary = {} # path -> true, queued or in flight
var _in_flight:Dictionary = {} # task id -> path
var _mutex := Mutex.new()
var _results:Array = [] # [path, mtime, Image or null], filled by worker threads


# Not in _init: entering the tree turns processing on for any script with _process.
func _ready() -> void:
	set_process(not _queue.is_empty() or not _in_flight.is_empty())

# On free, not on leaving the tree: a re-parent (e.g. stacking panels) shouldn't drop the queue.
func _notification(what:int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for task_id in _in_flight:
			WorkerThreadPool.wait_for_task_completion(task_id)
		_in_flight.clear()


## The cached thumbnail, or null. A miss queues the file; thumbnail_ready follows.
func request(path:String) -> Texture2D:
	var mtime = FileAccess.get_modified_time(path)
	var entry = _cache.get(path)
	if entry != null and entry[0] == mtime:
		return entry[1]
	if _failed.get(path, -1) == mtime or _queued.has(path):
		return null
	_queue.append(path)
	_queued[path] = true
	set_process(true)
	return null

## Drops queued work not yet started, e.g. when the folder changes. Loads in flight still land.
func cancel_pending() -> void:
	for path in _queue:
		_queued.erase(path)
	_queue.clear()

func clear() -> void:
	cancel_pending()
	_cache.clear()
	_failed.clear()


func _process(_delta:float) -> void:
	_mutex.lock()
	var results = _results
	_results = []
	_mutex.unlock()

	for result in results:
		var path:String = result[0]
		_queued.erase(path)
		var image:Image = result[2]
		if image == null:
			_failed[path] = result[1]
			continue
		var texture = ImageTexture.create_from_image(image)
		_store(path, result[1], texture)
		thumbnail_ready.emit(path, texture)

	for task_id in _in_flight.keys():
		if WorkerThreadPool.is_task_completed(task_id):
			WorkerThreadPool.wait_for_task_completion(task_id)
			_in_flight.erase(task_id)

	while _in_flight.size() < MAX_CONCURRENT and not _queue.is_empty():
		var path = _queue[0]
		_queue.remove_at(0)
		var task_id = WorkerThreadPool.add_task(_load_thumbnail.bind(path, thumb_size), false, "AssetBrowser thumbnail")
		_in_flight[task_id] = path

	if _queue.is_empty() and _in_flight.is_empty():
		set_process(false)


func _store(path:String, mtime:int, texture:Texture2D) -> void:
	_cache.erase(path) # re-insert at the end: the oldest entries are evicted first
	_cache[path] = [mtime, texture]
	while _cache.size() > MAX_ENTRIES:
		_cache.erase(_cache.keys()[0])


# Worker thread.
func _load_thumbnail(path:String, size:int) -> void:
	var mtime = FileAccess.get_modified_time(path)
	var image = load_thumbnail_image(path, size)
	_mutex.lock()
	_results.append([path, mtime, image])
	_mutex.unlock()


## Decodes [param path] and fits it in a [param size] box: shrunk smoothly, or grown by a whole
## factor with nearest filtering so pixel art stays crisp. Null when it can't be read.
static func load_thumbnail_image(path:String, size:int) -> Image:
	var file = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return null
	var length = file.get_length()
	if length <= 0 or length > MAX_SOURCE_BYTES:
		return null
	var bytes = file.get_buffer(length)
	file.close()

	var image = Image.new()
	var ext = path.get_extension().to_lower()
	var err:Error
	if ext == "svg":
		# Rasterize at the target size rather than scaling pixels.
		err = image.load_svg_from_buffer(bytes)
		var longest = maxi(image.get_width(), image.get_height())
		if err == OK and longest > 0 and longest != size:
			err = image.load_svg_from_buffer(bytes, float(size) / longest)
	else:
		err = _load_from_buffer(image, bytes, ext)
		if err == ERR_FILE_UNRECOGNIZED:
			err = image.load(path) # hdr; exr only where its loader is built (editor builds)
	if err != OK or image.is_empty():
		return null
	if image.is_compressed() and image.decompress() != OK:
		return null
	_fit(image, size)
	return image

static func _load_from_buffer(image:Image, bytes:PackedByteArray, ext:String) -> Error:
	match ext:
		"png": return image.load_png_from_buffer(bytes)
		"jpg", "jpeg": return image.load_jpg_from_buffer(bytes)
		"webp": return image.load_webp_from_buffer(bytes)
		"bmp": return image.load_bmp_from_buffer(bytes)
		"tga": return image.load_tga_from_buffer(bytes)
		"ktx": return image.load_ktx_from_buffer(bytes)
		"dds": return image.load_dds_from_buffer(bytes)
	return ERR_FILE_UNRECOGNIZED

static func _fit(image:Image, size:int) -> void:
	var w = image.get_width()
	var h = image.get_height()
	var longest = maxi(w, h)
	if longest > size:
		var scale = float(size) / longest
		image.resize(maxi(1, roundi(w * scale)), maxi(1, roundi(h * scale)), Image.INTERPOLATE_LANCZOS)
	elif longest * 2 <= size:
		var factor = size / longest
		image.resize(w * factor, h * factor, Image.INTERPOLATE_NEAREST)
