#! namespace AssetBrowser class FileCopier
extends Node

## Copies files into one folder on a worker thread, so slow sources (a NAS) don't freeze the UI.
## Copies are flat: each file keeps its name. Two sources with the same name never overwrite each
## other within a batch; the later one gets "name (2).ext".

enum Policy {
	SKIP, ## leave the existing file, don't copy
	OVERWRITE, ## replace the existing file
	KEEP_BOTH, ## copy as "name (2).ext"
}

signal progress(done:int, total:int)
signal finished(copied:int, skipped:int, failed:PackedStringArray)

var _task_id:= -1
var _mutex:= Mutex.new()
var _done:= 0
var _total:= 0
var _copied:= 0
var _skipped:= 0
var _failed:= PackedStringArray()


# Not in _init: entering the tree turns processing on for any script with _process.
func _ready() -> void:
	set_process(_task_id >= 0)

# On free, not on leaving the tree: re-parenting mid-copy (e.g. stacking panels) mustn't block
# the UI until a NAS copy finishes.
func _notification(what:int) -> void:
	if what == NOTIFICATION_PREDELETE and _task_id >= 0:
		WorkerThreadPool.wait_for_task_completion(_task_id)
		_task_id = -1

func is_busy() -> bool:
	return _task_id >= 0


## Source file names that already exist in [param dest_dir].
static func find_conflicts(paths:PackedStringArray, dest_dir:String) -> PackedStringArray:
	var conflicts = PackedStringArray()
	for path in paths:
		var file_name = path.get_file()
		if FileAccess.file_exists(dest_dir.path_join(file_name)) and not file_name in conflicts:
			conflicts.append(file_name)
	return conflicts

## [source, destination] pairs; destination "" means skipped.
static func plan(paths:PackedStringArray, dest_dir:String, policy:Policy) -> Array:
	var jobs = []
	var used = {} # destination names taken by this batch
	for path in paths:
		var target = dest_dir.path_join(path.get_file())
		if used.has(target):
			target = _unique_path(target, used)
		elif FileAccess.file_exists(target):
			match policy:
				Policy.SKIP: target = ""
				Policy.KEEP_BOTH: target = _unique_path(target, used)
		if not target.is_empty():
			used[target] = true
		jobs.append([path, target])
	return jobs

## Starts copying; false if a copy is already running.
func copy(paths:PackedStringArray, dest_dir:String, policy:Policy) -> bool:
	if is_busy():
		return false
	var jobs = plan(paths, dest_dir, policy)
	_done = 0
	_total = jobs.size()
	_copied = 0
	_skipped = 0
	_failed = PackedStringArray()
	DirAccess.make_dir_recursive_absolute(dest_dir)
	_task_id = WorkerThreadPool.add_task(_run.bind(jobs), false, "AssetBrowser copy")
	set_process(true)
	return true


func _process(_delta:float) -> void:
	if _task_id < 0:
		set_process(false)
		return
	_mutex.lock()
	var done = _done
	_mutex.unlock()
	progress.emit(done, _total)
	if not WorkerThreadPool.is_task_completed(_task_id):
		return
	WorkerThreadPool.wait_for_task_completion(_task_id)
	_task_id = -1
	set_process(false)
	finished.emit(_copied, _skipped, _failed)

# Worker thread.
func _run(jobs:Array) -> void:
	for job in jobs:
		var source:String = job[0]
		var target:String = job[1]
		var skipped = target.is_empty()
		var failed = false
		if not skipped:
			failed = not FileAccess.file_exists(source) or DirAccess.copy_absolute(source, target) != OK
		_mutex.lock()
		if skipped:
			_skipped += 1
		elif failed:
			_failed.append(source)
		else:
			_copied += 1
		_done += 1
		_mutex.unlock()

static func _unique_path(target:String, used:Dictionary) -> String:
	var base = target.get_basename()
	var ext = target.get_extension()
	var n = 2
	while true:
		var candidate = "%s (%d)%s" % [base, n, "." + ext if not ext.is_empty() else ""]
		if not used.has(candidate) and not FileAccess.file_exists(candidate):
			return candidate
		n += 1
	return target
