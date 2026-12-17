extends RefCounted

## Collections: the store over Collections.Manager, FileCopier, FileList's fixed mode and drag,
## the panel's tabs and the workspace wiring. Writes only under user://asset_browser_collections_test/.

const CollectionStore = preload("res://addons/_lib/asset_browser/src/collection_store.gd")
const FileCopier = preload("res://addons/_lib/asset_browser/src/file_copier.gd")
const FileList = preload("res://addons/_lib/asset_browser/src/file_list.gd")
const Workspace = preload("res://addons/_lib/asset_browser/src/workspace.gd")

static var _checks:int
static var _failures:Array[String]
static var _root:String


static func run_tests() -> Dictionary:
	_checks = 0
	_failures = []
	_root = ProjectSettings.globalize_path("user://asset_browser_collections_test/")
	_remove_dir(_root)
	for dir in ["store", "src_a", "src_b", "dest"]:
		DirAccess.make_dir_recursive_absolute(_root + dir)
	_write(_root + "src_a/kick.wav", "kick a")
	_write(_root + "src_b/kick.wav", "kick b")
	_write(_root + "src_a/snare.wav", "snare")
	_write(_root + "dest/kick.wav", "old kick")

	_test_store()
	_test_copy_plan()
	await _test_copy()
	await _test_file_list()
	await _test_workspace()
	_remove_dir(_root)
	var output:Array = ["AssetBrowser collections: %d checks, %d failures" % [_checks, _failures.size()]]
	output.append_array(_failures)
	return {"result": _failures.size(), "output": output, "completed": true}


static func _test_store() -> void:
	var dir = _root + "store/"
	var store = CollectionStore.new(dir)
	var kick = _root + "src_a/kick.wav"
	var snare = _root + "src_a/snare.wav"
	_check("create", store.create("Drums") and store.names() == PackedStringArray(["Drums"]))
	_check("duplicate and invalid names refused", not store.create("Drums") and not store.create("a/b") and not store.create(""))
	_check("add skips duplicates and folders", store.add("Drums", [kick, snare, kick, _root + "src_a/"]) == 2)
	_check("paths keep their order", store.paths("Drums") == PackedStringArray([kick, snare]))
	var reloaded = CollectionStore.new(dir)
	_check("saved to disk", reloaded.paths("Drums") == PackedStringArray([kick, snare]))
	store.remove("Drums", [kick])
	_check("remove", store.paths("Drums") == PackedStringArray([snare]))
	_check("rename", store.rename("Drums", "Perc") and store.names() == PackedStringArray(["Perc"]) and store.paths("Perc") == PackedStringArray([snare]))
	var changes = [0]
	store.changed.connect(func(): changes[0] += 1)
	store.erase("Perc", false)
	_check("erase without asking", store.names().is_empty() and DirAccess.get_files_at(dir).is_empty() and changes[0] > 0)


static func _test_copy_plan() -> void:
	var dest = _root + "dest"
	var sources = PackedStringArray([_root + "src_a/kick.wav", _root + "src_b/kick.wav", _root + "src_a/snare.wav"])
	_check("conflicts are names already in the destination", FileCopier.find_conflicts(sources, dest) == PackedStringArray(["kick.wav"]))
	var targets = func(policy): return FileCopier.plan(sources, dest, policy).map(func(job): return job[1].get_file())
	_check("skip", targets.call(FileCopier.Policy.SKIP) == ["", "", "snare.wav"])
	_check("overwrite: the batch's second kick doesn't replace its first", targets.call(FileCopier.Policy.OVERWRITE) == ["kick.wav", "kick (2).wav", "snare.wav"])
	_check("keep both", targets.call(FileCopier.Policy.KEEP_BOTH) == ["kick (2).wav", "kick (3).wav", "snare.wav"])


static func _test_copy() -> void:
	var tree = Engine.get_main_loop() as SceneTree
	var copier = FileCopier.new()
	tree.root.add_child(copier)
	_check("an idle copier doesn't process", not copier.is_processing())
	var result = []
	copier.finished.connect(func(copied, skipped, failed): result.append([copied, skipped, failed]))
	var dest = _root + "dest"
	var sources = PackedStringArray([_root + "src_a/kick.wav", _root + "src_b/kick.wav", _root + "src_a/missing.wav"])
	_check("copy starts", copier.copy(sources, dest, FileCopier.Policy.KEEP_BOTH))
	_check("one copy at a time", not copier.copy(sources, dest, FileCopier.Policy.SKIP))
	await _wait_until(func(): return not result.is_empty(), 5.0)
	_check("copy reports copied, skipped and failed", not result.is_empty() and result[0][0] == 2 and result[0][1] == 0 and result[0][2] == PackedStringArray([_root + "src_a/missing.wav"]))
	_check("copies landed with unique names, the original untouched",
		FileAccess.get_file_as_string(dest + "/kick.wav") == "old kick"
		and FileAccess.get_file_as_string(dest + "/kick (2).wav") == "kick a"
		and FileAccess.get_file_as_string(dest + "/kick (3).wav") == "kick b")
	copier.queue_free()
	await tree.process_frame


static func _test_file_list() -> void:
	var tree = Engine.get_main_loop() as SceneTree
	var list = FileList.new()
	list.size = Vector2(300, 300)
	tree.root.add_child(list)
	var kick = _root + "src_a/kick.wav"
	list.set_fixed_paths([kick, _root + "src_a/missing.wav"])
	_check("fixed list shows exactly its paths", list.item_count == 2 and list.get_item_text(0) == "kick.wav" and list.is_fixed())
	_check("missing file gets the broken icon", list.get_item_icon(1) == AssetBrowser.Icons.get_icon(&"FileBroken"))
	await tree.process_frame
	var center = list.get_item_rect(0).get_center()
	_check("dragging an unselected item carries it", list.get_drag_paths(center) == PackedStringArray([kick]))
	list.select(1)
	_check("dragging carries the selection when it's grabbed", list.get_drag_paths(list.get_item_rect(1).get_center()) == PackedStringArray([_root + "src_a/missing.wav"]))
	var other = FileList.new()
	var data = {"type": FileList.DRAG_TYPE, "files": [kick], "from": other}
	_check("no drop without a handler", not list._can_drop_data(Vector2.ZERO, data))
	var dropped = []
	list.drop_handler = func(paths): dropped.append(paths)
	_check("drops from another list", list._can_drop_data(Vector2.ZERO, data))
	_check("no drop onto itself", not list._can_drop_data(Vector2.ZERO, {"type": FileList.DRAG_TYPE, "files": [kick], "from": list}))
	list._drop_data(Vector2.ZERO, data)
	_check("drop hands over the paths", dropped == [PackedStringArray([kick])])
	var deleted = []
	list.delete_requested.connect(func(paths): deleted.append(paths))
	var key = InputEventKey.new()
	key.keycode = KEY_DELETE
	key.pressed = true
	list._gui_input(key)
	_check("delete in a fixed list asks to remove the selection", deleted.size() == 1)
	other.free()
	list.queue_free()
	await tree.process_frame


static func _test_workspace() -> void:
	var tree = Engine.get_main_loop() as SceneTree
	var workspace = Workspace.new(_root + "workspace_store/")
	workspace.size = Vector2(1200, 700)
	tree.root.add_child(workspace)
	await tree.process_frame
	var panel = workspace.collections
	var kick = _root + "src_a/kick.wav"
	_check("starts empty with a hint", panel.tabs.get_tab_count() == 0 and panel.empty_label.visible)

	workspace.store.create("Picks")
	_check("a new collection gets a tab", panel.get_view_names() == PackedStringArray(["Picks"]) and not panel.empty_label.visible)
	var view = panel.get_view("Picks")
	view.file_list.drop_handler.call(PackedStringArray([kick]))
	_check("dropping on a collection adds the files", workspace.store.paths("Picks") == PackedStringArray([kick]) and view.file_list.item_count == 1)

	panel._rename("Picks", "Keepers")
	_check("rename keeps the tab and its view", panel.get_view("Keepers") == view and panel.tabs.get_tab_bar().get_tab_title(0) == "Keepers")

	workspace.browser.navigate_to(_root + "src_a/")
	workspace.browser._show_context_menu(PackedStringArray([_root + "src_a/snare.wav"]), false)
	var menu:PopupMenu = workspace.browser._context_menu
	var add_index = -1
	for i in menu.item_count:
		if menu.get_item_text(i) == "Add to Collection":
			add_index = i
	_check("browser menu offers Add to Collection", add_index >= 0)
	if add_index >= 0:
		var submenu = menu.get_item_submenu_node(add_index)
		submenu.id_pressed.emit(0)
		_check("the submenu adds to that collection", workspace.store.paths("Keepers") == PackedStringArray([kick, _root + "src_a/snare.wav"]))
	menu.hide()
	workspace.browser._show_context_menu(PackedStringArray([_root + "src_a/"]), false)
	var has_add = false
	for i in workspace.browser._context_menu.item_count:
		has_add = has_add or workspace.browser._context_menu.get_item_text(i) == "Add to Collection"
	_check("folders alone don't offer it", not has_add)
	workspace.browser._context_menu.hide()

	panel.destinations["Keepers"] = _root + "dest"
	workspace.set_collections_visible(false)
	var state = workspace.get_state()
	_check("state has the collections settings", state.collections_visible == false and state.current_collection == "Keepers" and state.copy_destinations == {"Keepers": _root + "dest"} and state.has("browser"))
	workspace.set_state({"browser": state.browser, "collections_visible": true, "copy_destinations": {"Keepers": "/tmp"}})
	_check("state restores", panel.visible and panel.get_view("Keepers").last_destination == "/tmp")

	await workspace.store.erase("Keepers", false)
	_check("an erased collection loses its tab", panel.tabs.get_tab_count() == 0 and panel.empty_label.visible)
	workspace.queue_free()
	await tree.process_frame


static func _write(path:String, text:String) -> void:
	var file = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)

static func _remove_dir(dir:String) -> void:
	if not DirAccess.dir_exists_absolute(dir):
		return
	for sub in DirAccess.get_directories_at(dir):
		_remove_dir(dir.path_join(sub))
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))
	DirAccess.remove_absolute(dir)

static func _wait_until(condition:Callable, timeout:float) -> void:
	var tree = Engine.get_main_loop() as SceneTree
	var start = Time.get_ticks_msec()
	while not condition.call() and Time.get_ticks_msec() - start < timeout * 1000:
		await tree.create_timer(0.05).timeout

static func _check(name:String, passed:bool) -> void:
	_checks += 1
	if not passed:
		_failures.append("FAIL: " + name)
