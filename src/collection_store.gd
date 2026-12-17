#! namespace AssetBrowser class CollectionStore
extends RefCounted

## Named, ordered file lists, saved as JSON by the Collections library's Manager. The folder is
## outside the app's user:// so other tools (an editor plugin) can read the same collections.
## Manager reloads every collection from disk after a save, replacing the objects, so this keys
## everything by name and looks collections up again on each call.

const CollectionManager = preload("uid://dlnci4lmh3jml") #! resolve Collections.Manager

signal changed

var manager:CollectionManager


## [param dir] defaults to default_dir().
func _init(dir:String = "") -> void:
	manager = CollectionManager.new()
	manager.collections_dir = dir if not dir.is_empty() else default_dir()
	manager.load_all_collections()
	manager.collections_updated.connect(changed.emit)

## ~/Library/Application Support/Godot/asset_browser/collections/ on macOS.
static func default_dir() -> String:
	return OS.get_data_dir().path_join("Godot/asset_browser/collections/")

func get_dir() -> String:
	return manager.collections_dir

## Collection names in natural, case-insensitive order.
func names() -> PackedStringArray:
	var out:Array = manager.collections.keys()
	out.sort_custom(func(a:String, b:String): return a.naturalnocasecmp_to(b) < 0)
	return PackedStringArray(out)

func has(collection_name:String) -> bool:
	return manager.has_collection(collection_name)

## Paths in the order they were added.
func paths(collection_name:String) -> PackedStringArray:
	var collection = manager.get_collection(collection_name)
	return PackedStringArray(collection.get_file_paths()) if collection != null else PackedStringArray()

## Adds files (folders are skipped) and returns how many were new.
func add(collection_name:String, file_paths:PackedStringArray) -> int:
	var collection = manager.get_collection(collection_name)
	if collection == null:
		return 0
	var added = 0
	for path in file_paths:
		if path.ends_with("/") or path.is_empty():
			continue
		if collection.new_file(path):
			added += 1
	if added > 0:
		manager.save_collection(collection)
	return added

func remove(collection_name:String, file_paths:PackedStringArray) -> void:
	var collection = manager.get_collection(collection_name)
	if collection == null or file_paths.is_empty():
		return
	var existing = collection.get_file_paths()
	for path in file_paths:
		if path in existing:
			collection.remove_file(path)
	manager.save_collection(collection)

## A valid name is non-empty, a valid file name, and not taken.
func is_name_available(collection_name:String) -> bool:
	return not collection_name.is_empty() and collection_name.is_valid_filename() and not has(collection_name)

func create(collection_name:String) -> bool:
	if not is_name_available(collection_name):
		return false
	manager.new_collection(collection_name)
	return true

func rename(old_name:String, new_name:String) -> bool:
	var collection = manager.get_collection(old_name)
	if collection == null or not is_name_available(new_name):
		return false
	return manager.rename_collection(collection, new_name)

## Deletes the collection's file; asks first unless [param confirm] is false.
func erase(collection_name:String, confirm:=true) -> void:
	var collection = manager.get_collection(collection_name)
	if collection != null:
		await manager.erase_collection(collection, confirm)

## Re-reads the folder, e.g. after another process changed it.
func reload() -> void:
	manager.load_all_collections()
	changed.emit()
