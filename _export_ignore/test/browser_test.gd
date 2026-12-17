extends RefCounted

## Exercises the browser against a fixture folder written under user:// at run time:
## images, a glb exported here with GLTFDocument, a wav, text and nested folders.

const FileKinds = preload("res://addons/_lib/asset_browser/src/file_kinds.gd")
const FileList = preload("res://addons/_lib/asset_browser/src/file_list.gd")
const ThumbnailCache = preload("res://addons/_lib/asset_browser/src/thumbnail_cache.gd")
const PreviewPanel = preload("res://addons/_lib/asset_browser/src/preview_panel.gd")
const PlacesPanel = preload("res://addons/_lib/asset_browser/src/places_panel.gd")
const Browser = preload("res://addons/_lib/asset_browser/src/browser.gd")

static var _checks:int
static var _failures:Array[String]
static var _root:String


static func run_tests() -> Dictionary:
	_checks = 0
	_failures = []
	_root = _make_fixture()
	_test_file_kinds()
	_test_listing()
	await _test_thumbnails()
	await _test_preview_panel()
	await _test_browser()
	await _test_side_panels()
	await _test_places()
	_remove_dir(_root)
	var output:Array = ["AssetBrowser: %d checks, %d failures" % [_checks, _failures.size()]]
	output.append_array(_failures)
	return {"result": _failures.size(), "output": output, "completed": true}


static func _test_file_kinds() -> void:
	_check("png is an image", FileKinds.get_category("/a/b.PNG") == "Image" and FileKinds.is_image("/a/b.png"))
	_check("glb previews as a model", FileKinds.get_preview("/a/b.glb") == FileKinds.Preview.MODEL)
	_check("obj is a model without preview", FileKinds.get_filter_category("/a/b.obj") == "Model" and FileKinds.get_preview("/a/b.obj") == FileKinds.Preview.NONE)
	_check("tscn previews as text", FileKinds.get_preview("/a/b.tscn") == FileKinds.Preview.TEXT)
	_check("folders and unknowns", FileKinds.get_category("/a/b/") == FileKinds.FOLDER and FileKinds.get_category("/a/b.xyz") == FileKinds.OTHER)
	_check("describe", FileKinds.describe("/a/b.wav") == "WAV audio" and FileKinds.describe("/a/") == "Folder")
	_check("filter menu omits folded variants", not "Model (no preview)" in FileKinds.get_filter_categories())


static func _test_listing() -> void:
	var paths = FileList.get_paths_at_dir(_root)
	_check("folders come first", paths[0] == _root + "nested/")
	var names = Array(paths).map(func(p): return p.get_file())
	_check("natural sort", names.find("file2.txt") < names.find("file10.txt"))
	_check("hidden files skipped by default", not ".hidden.txt" in names)
	_check("root detection", FileList.is_root_dir("/") and FileList.is_root_dir("C:/") and not FileList.is_root_dir("/a/"))


static func _test_thumbnails() -> void:
	var tree = Engine.get_main_loop() as SceneTree
	var cache = ThumbnailCache.new()
	cache.thumb_size = 64
	tree.root.add_child(cache)
	var ready:Dictionary = {}
	cache.thumbnail_ready.connect(func(path, texture): ready[path] = texture)
	var big = _root + "big.png"
	var tiny = _root + "tiny.png"
	var svg = _root + "icon.svg"
	var broken = _root + "broken.png"
	for path in [big, tiny, svg, broken]:
		_check("first request misses: " + path.get_file(), cache.request(path) == null)
	await _wait_until(func(): return ready.size() >= 3, 5.0)
	_check("big image shrinks to fit", ready.has(big) and ready[big].get_width() == 64 and ready[big].get_height() == 32)
	_check("tiny image grows by a whole factor", ready.has(tiny) and ready[tiny].get_width() == 64)
	_check("svg rasterizes at thumb size", ready.has(svg) and ready[svg].get_width() == 64)
	_check("broken image reports nothing", not ready.has(broken))
	_check("second request hits the cache", cache.request(big) == ready.get(big))
	cache.queue_free()


static func _test_preview_panel() -> void:
	var tree = Engine.get_main_loop() as SceneTree
	var panel = PreviewPanel.new()
	panel.size = Vector2(400, 400)
	tree.root.add_child(panel)
	panel.preview_file(_root + "big.png")
	_check("image preview shows the texture", panel._texture_preview.is_inside_tree() and panel._texture_preview.texture.get_width() == 128)
	_check("image details include dimensions", panel._details.extra_label.text == "128 × 64")
	panel.preview_file(_root + "file2.txt")
	_check("text preview loads the file", panel._text_preview.is_inside_tree() and panel._text_preview.text == "two")
	panel.preview_file(_root + "tone.wav")
	_check("audio preview", panel._audio_preview.is_inside_tree())
	_check("audio waits without autoplay", not panel._audio_preview._player.playing)
	panel.preview_file(_root + "file2.txt")
	panel.audio_autoplay = true
	panel.preview_file(_root + "tone.wav", false)
	_check("re-showing (no autoplay) stays quiet", not panel._audio_preview._player.playing)
	panel.preview_file(_root + "file2.txt")
	panel.preview_file(_root + "tone.wav")
	_check("autoplay plays on selection", panel._audio_preview._player.playing)
	_check("autoplay toggle shows on", panel._audio_preview._autoplay_button.button_pressed)
	panel.audio_loop = true
	panel._audio_preview._player.stop()
	panel._audio_preview._on_finished()
	_check("loop replays at the end", panel._audio_preview._player.playing)
	panel.audio_loop = false
	panel._audio_preview._player.stop()
	panel._audio_preview._on_finished()
	_check("without loop the end stops", not panel._audio_preview._player.playing)
	panel.audio_autoplay = false
	# The AudioServer frees stopped playbacks a little later; quitting first reports them leaked.
	await tree.create_timer(0.3).timeout
	panel.preview_file(_root + "box.glb")
	await tree.process_frame
	_check("glb instances in the 3D viewer", panel._scene_preview.is_inside_tree() and not panel._scene_preview.node_3d_viewer.mesh_manager.get_loaded_paths().is_empty())
	var viewer_3d = panel._scene_preview.node_3d_viewer
	viewer_3d._on_options_button_clicked() # crashed outside the editor on string icon names
	var menu:PopupMenu = viewer_3d.right_click_handler.popup
	_check("3D options menu opens with icons", is_instance_valid(menu) and menu.item_count >= 4 and menu.get_item_icon(0) != null)
	menu.hide()
	panel.preview_file(_root + "nested/")
	_check("folder shows an icon", panel._texture_preview.is_inside_tree() and panel._texture_preview.texture != null)
	panel.preview_file(_root + "model.obj")
	_check("obj shows an icon", panel._texture_preview.is_inside_tree())
	panel.clear()
	_check("clear empties the panel", panel._preview_vbox.get_child_count() == 0)
	panel.queue_free()
	await tree.process_frame


static func _test_browser() -> void:
	var tree = Engine.get_main_loop() as SceneTree
	var browser = Browser.new()
	tree.root.add_child(browser)
	await tree.process_frame

	_check("navigate to a folder", browser.navigate_to(_root) and browser.current_dir == _root)
	await tree.process_frame
	var row_height = browser.toolbar.size.y
	browser._edit_path(true)
	await tree.process_frame
	_check("typing a path keeps the toolbar height (%s -> %s)" % [row_height, browser.toolbar.size.y], row_height > 0 and browser.toolbar.size.y == row_height)
	browser._edit_path(false)
	_check("parent row shown", browser.file_list.get_item_text(0) == FileList.PARENT_ROW_TEXT)
	_check("missing path refused", not browser.navigate_to(_root + "nope/") and browser.current_dir == _root)
	_check("navigate to a file selects it", browser.navigate_to(_root + "nested/deep.txt") and browser.current_dir == _root + "nested/" and browser.file_list.get_selected_paths() == PackedStringArray([_root + "nested/deep.txt"]))
	browser.navigate_up()
	_check("up selects the folder we came from", browser.current_dir == _root and browser.file_list.get_selected_paths() == PackedStringArray([_root + "nested/"]))
	browser.history_back()
	_check("history back", browser.current_dir == _root + "nested/")
	browser.history_forward()
	_check("history forward", browser.current_dir == _root)
	browser.file_list.double_clicked.emit(_root + "file2.txt")
	_check("activating a file stays put (opening is explicit)", browser.current_dir == _root)
	browser.file_list.double_clicked.emit(_root + "nested/")
	_check("activating a folder enters it", browser.current_dir == _root + "nested/")
	browser.navigate_to(_root)
	_check("~ expands", Browser.expand_path("~/x") == OS.get_environment("HOME").path_join("x"))
	_check("path sections", Browser._get_dir_sections("/a/b/") == PackedStringArray(["/", "/a/", "/a/b/"]))

	browser.search_bar.line_edit.text = "deep.txt"
	await browser._on_query_changed()
	_check("recursive search finds nested files", _result_names(browser) == ["deep.txt"])
	_check("search hides the parent row", browser.file_list.get_item_text(0) != FileList.PARENT_ROW_TEXT)
	browser.search_bar.recursive = false
	await browser._on_query_changed()
	_check("folder-only search", _result_names(browser).is_empty())
	browser.search_bar.recursive = true
	browser.search_bar.line_edit.text = "e:png"
	await browser._on_query_changed()
	_check("extension filter", _sorted(_result_names(browser)) == ["big.png", "broken.png", "tiny.png"])
	browser.search_bar.line_edit.text = ""
	for i in browser.search_bar.type_filter.item_count:
		if browser.search_bar.type_filter.get_item_text(i) == "Image":
			browser.search_bar.type_filter.select(i)
	var category = browser.search_bar.get_category()
	await browser._on_query_changed()
	_check("category filter", category == "Image" and _sorted(_result_names(browser)) == ["big.png", "broken.png", "icon.svg", "tiny.png"])
	browser.search_bar.clear()
	await browser._on_query_changed()
	_check("clearing the search restores the folder", not browser.file_list.is_searching() and browser.file_list.get_item_text(0) == FileList.PARENT_ROW_TEXT)

	browser._on_view_menu_pressed()
	var menu:PopupMenu = browser._view_menu
	_check("view menu lists its four toggles", menu.item_count == 4 and not menu.is_item_checked(0) and menu.is_item_checked(1) and menu.is_item_checked(2) and not menu.is_item_checked(3))
	menu.hide()
	browser._on_view_menu_id(Browser.ViewId.HIDDEN)
	_check("show hidden lists dotfiles", (_root + ".hidden.txt") in browser.file_list._index_by_path)
	browser._on_view_menu_id(Browser.ViewId.HIDDEN)
	_check("hide hidden again", not (_root + ".hidden.txt") in browser.file_list._index_by_path)
	browser._on_view_menu_id(Browser.ViewId.PREVIEW)
	_check("view menu hides the preview", not browser.preview_panel.visible)
	browser._on_view_menu_id(Browser.ViewId.PREVIEW)

	browser.set_state({"show_hidden": true, "audio_autoplay": true, "audio_loop": true})
	var restored = browser.get_state()
	_check("new settings round-trip", restored.show_hidden and restored.audio_autoplay and restored.audio_loop)
	browser.set_state({})
	_check("settings default off", not browser.get_state().show_hidden and not browser.get_state().audio_autoplay)

	var state = browser.get_state()
	browser.set_display_as_list(true)
	_check("list view", browser.get_state().display_as_list and browser.file_list.max_columns == 1)
	browser.set_state(state)
	_check("state round-trips", browser.get_state().display_as_list == state.display_as_list)

	var player = browser.preview_panel._audio_preview._player
	browser.preview_panel.audio_autoplay = true
	browser.navigate_to(_root + "tone.wav")
	await tree.create_timer(0.25).timeout
	_check("selecting audio autoplays", player.playing)
	player.stop()
	browser.set_panels_stacked(true)
	await tree.create_timer(0.25).timeout
	_check("stacking re-shows the preview without playing", not player.playing and browser.preview_panel.active_preview_path == _root + "tone.wav")
	browser.set_panels_stacked(false)
	await tree.create_timer(0.25).timeout
	_check("unstacking stays quiet too", not player.playing)
	browser.set_preview_visible(false)
	browser.set_preview_visible(true)
	await tree.create_timer(0.25).timeout
	_check("showing the preview again stays quiet", not player.playing)
	browser.navigate_to(_root + "file2.txt")
	await tree.create_timer(0.25).timeout
	browser.navigate_to(_root + "tone.wav")
	await tree.create_timer(0.25).timeout
	_check("selecting it again autoplays", player.playing)
	player.stop()
	browser.preview_panel.audio_autoplay = false
	await tree.create_timer(0.3).timeout # let the AudioServer free the stopped playback
	browser.queue_free()
	await tree.process_frame


static func _test_side_panels() -> void:
	var tree = Engine.get_main_loop() as SceneTree
	var browser = Browser.new()
	tree.root.add_child(browser)
	await tree.process_frame
	browser.size = Vector2(1100, 600)
	var side = Control.new()
	side.custom_minimum_size.x = 100
	browser.add_side_panel(side, 250)
	browser.set_panel_width(browser.preview_panel, 300)
	await _settle_layout()
	var near = func(a:float, b:float): return absf(a - b) <= 2.0
	_check("preview and side panel at their widths (%s, %s)" % [browser.preview_panel.size.x, side.size.x], near.call(browser.preview_panel.size.x, 300) and near.call(side.size.x, 250))
	var toolbar_width = browser.toolbar.size.x
	browser.set_panel_visible(side, false)
	await _settle_layout()
	_check("hiding the side panel keeps the preview width (%s)" % browser.preview_panel.size.x, not side.visible and near.call(browser.preview_panel.size.x, 300))
	_check("the toolbar keeps its width", browser.toolbar.size.x == toolbar_width)
	_check("a hidden panel remembers its width", browser.get_panel_width(side) == 250)
	browser.set_panel_visible(side, true)
	browser.set_preview_visible(false)
	await _settle_layout()
	_check("side panel alone at its width (%s)" % side.size.x, near.call(side.size.x, 250))
	browser.set_preview_visible(true)
	await _settle_layout()
	_check("both back at their widths (%s, %s)" % [browser.preview_panel.size.x, side.size.x], near.call(browser.preview_panel.size.x, 300) and near.call(side.size.x, 250))
	browser.set_panel_width(side, 5000)
	await _settle_layout()
	_check("an oversized panel leaves the list its minimum (%s)" % browser.file_list.size.x, browser.file_list.size.x >= browser.file_list.get_combined_minimum_size().x - 1)

	browser.set_panel_width(side, 250)
	browser.set_panel_width(browser._stack, 320)
	browser._stack_preview_height = 180
	await _settle_layout()
	browser.set_panels_stacked(true)
	await _settle_layout()
	var stack = browser._stack
	_check("stacking moves both panels into one column, preview last", stack.visible and side.get_parent() == stack and stack.get_child(stack.get_child_count() - 1) == browser.preview_panel)
	_check("stack width and preview height (%s, %s)" % [stack.size.x, browser.preview_panel.size.y], near.call(stack.size.x, 320) and near.call(browser.preview_panel.size.y, 180))
	_check("stacked panels keep their side-by-side widths", browser.get_panel_width(browser.preview_panel) == 300 and browser.get_panel_width(side) == 250)
	browser.set_preview_visible(false)
	await _settle_layout()
	_check("without the preview the other panel fills the stack", stack.visible and near.call(side.size.y, stack.size.y))
	browser.set_preview_visible(true)
	await _settle_layout()
	_check("the preview comes back at its height (%s)" % browser.preview_panel.size.y, near.call(browser.preview_panel.size.y, 180))
	var stacked_state = browser.get_state()
	_check("stacked state", stacked_state.panels_stacked and near.call(stacked_state.stack_width, 320) and near.call(stacked_state.stack_preview_height, 180))
	browser.set_panels_stacked(false)
	await _settle_layout()
	_check("unstacking restores the order and widths (%s, %s)" % [browser.preview_panel.size.x, side.size.x],
		not stack.visible and side.get_parent() == browser.split and browser.preview_panel.get_index() < side.get_index()
		and near.call(browser.preview_panel.size.x, 300) and near.call(side.size.x, 250))
	browser.set_state(stacked_state)
	await _settle_layout()
	_check("state restores stacking", browser.is_panels_stacked() and near.call(stack.size.x, 320))
	browser.set_panels_stacked(false)
	browser.queue_free()
	await tree.process_frame

static func _test_places() -> void:
	var tree = Engine.get_main_loop() as SceneTree
	var nested = _root + "nested/"
	var deeper = _root + "nested/deeper/"
	var missing = _root + "does_not_exist/"

	var panel = PlacesPanel.new()
	panel.size = Vector2(200, 300)
	tree.root.add_child(panel)
	await tree.process_frame
	var changes = [0]
	panel.places_changed.connect(func(): changes[0] += 1)
	_check("places starts empty with hint", panel.item_list.item_count == 0 and panel.empty_label.visible)
	_check("add_place normalizes and adds", panel.add_place(_root.trim_suffix("/")) and panel.has_path(_root) and panel.item_list.item_count == 1 and not panel.empty_label.visible)
	_check("duplicate place rejected", not panel.add_place(_root))
	_check("add_places skips files and duplicates", panel.add_places(PackedStringArray([_root, _root + "file2.txt", nested])) == 1 and panel.item_list.item_count == 2)
	_check("missing place uses broken icon", panel.add_place(missing) and panel.item_list.get_item_icon(2) == AssetBrowser.Icons.get_icon(&"FileBroken"))
	_check("rename_at updates display name", panel.rename_at(1, "Subfolder") and panel.item_list.get_item_text(1) == "Subfolder")
	panel.move_item(1, 0)
	_check("move_item reorders places", panel.get_places()[0].path == nested and panel.get_places()[1].path == _root)
	panel.remove_at(2)
	_check("remove_at deletes place", not panel.has_path(missing) and panel.item_list.item_count == 2)
	_check("places mutations emit places_changed", changes[0] >= 5)

	var file_drag = {"type": FileList.DRAG_TYPE, "files": [_root + "file2.txt"], "from": null}
	var dup_drag = {"type": FileList.DRAG_TYPE, "files": [nested], "from": null}
	var dir_drag = {"type": FileList.DRAG_TYPE, "files": [deeper], "from": null}
	_check("places rejects file-only and duplicate drops", not panel._can_drop_list_data(Vector2.ZERO, file_drag) and not panel._can_drop_list_data(Vector2.ZERO, dup_drag))
	_check("places accepts new folder drop", panel._can_drop_list_data(Vector2.ZERO, dir_drag))
	panel._drop_list_data(Vector2.ZERO, dir_drag)
	_check("dropping folder adds it to places", panel.has_path(deeper) and panel.item_list.item_count == 3)
	await tree.process_frame
	var reorder_drag = {"type": PlacesPanel.DRAG_TYPE, "from": panel, "index": 2}
	_check("places accepts internal reorder drag", panel._can_drop_list_data(Vector2.ZERO, reorder_drag))
	panel._drop_list_data(panel.item_list.get_item_rect(0).get_center(), reorder_drag)
	_check("internal drop moves item to target slot", panel.get_places()[0].path == deeper)
	panel.queue_free()
	await tree.process_frame

	var browser = Browser.new()
	tree.root.add_child(browser)
	await tree.process_frame
	browser.size = Vector2(1100, 600)
	await _settle_layout()
	var near = func(a:float, b:float): return absf(a - b) <= 2.0

	browser.places_panel.set_places([])
	browser.navigate_to(_root)
	_check("add button enabled for unbookmarked dir", not browser.places_panel.add_button.disabled)
	browser.places_panel.add_button.pressed.emit()
	_check("add button bookmarks current dir and disables", browser.places_panel.has_path(_root) and browser.places_panel.add_button.disabled)

	browser._show_context_menu(PackedStringArray([nested]), false)
	var has_add = func(m:PopupMenu, text:String):
		for i in m.item_count:
			if m.get_item_text(i) == text:
				return true
		return false
	_check("folder context menu offers Add to Places", has_add.call(browser._context_menu, "Add to Places"))
	browser._context_menu.hide()
	browser.set_places_visible(false)
	browser._on_context_menu_id(Browser.MenuId.ADD_TO_PLACES)
	_check("Add to Places adds folder and reveals sidebar", browser.places_panel.has_path(nested) and browser.places_panel.visible and browser.places_button.button_pressed)
	browser._show_context_menu(PackedStringArray([nested]), false)
	_check("already-bookmarked folder omits Add to Places", not has_add.call(browser._context_menu, "Add to Places"))
	browser._context_menu.hide()
	browser._show_context_menu(PackedStringArray([_root + "file2.txt"]), false)
	_check("file context menu omits Add to Places", not has_add.call(browser._context_menu, "Add to Places"))
	browser._context_menu.hide()

	browser.navigate_to(deeper)
	browser._show_context_menu(PackedStringArray([deeper]), true)
	_check("background context menu offers Add Folder to Places", has_add.call(browser._context_menu, "Add Folder to Places"))
	browser._context_menu.hide()

	browser._on_path_bar_right_clicked(browser.path_bar.get_section_count() - 1)
	_check("path bar right-click offers Add to Places", has_add.call(browser._path_bar_menu, "Add to Places"))
	browser._path_bar_menu.hide()

	browser.places_panel._on_item_selected(1)
	_check("clicking a place navigates the browser", browser.current_dir == nested)

	browser.set_places_width(210)
	browser.set_panel_width(browser.preview_panel, 300)
	await _settle_layout()
	_check("places and preview at their widths (%s, %s)" % [browser.places_panel.size.x, browser.preview_panel.size.x],
		near.call(browser.places_panel.size.x, 210) and near.call(browser.preview_panel.size.x, 300))
	browser.places_button.button_pressed = false
	await _settle_layout()
	_check("toolbar button hides places and keeps preview width", not browser.places_panel.visible and near.call(browser.preview_panel.size.x, 300) and browser.get_places_width() == 210)
	browser._on_view_menu_id(Browser.ViewId.PLACES)
	await _settle_layout()
	_check("view menu restores places and button syncs (%s)" % browser.places_panel.size.x,
		browser.places_panel.visible and browser.places_button.button_pressed and near.call(browser.places_panel.size.x, 210))

	var saved = browser.get_state()
	browser.set_state({"places": [], "places_visible": false, "places_width": 190})
	await _settle_layout()
	_check("set_state preserves explicit empty places list", browser.places_panel.get_places().is_empty() and not browser.places_panel.visible and browser.get_places_width() == 190)
	browser.set_state(saved)
	await _settle_layout()
	_check("state round-trips places list, visibility, and width", browser.places_panel.has_path(nested) and browser.places_panel.visible and near.call(browser.places_panel.size.x, 210))
	browser.queue_free()
	await tree.process_frame

static func _settle_layout() -> void:
	var tree = Engine.get_main_loop() as SceneTree
	for i in 3:
		await tree.process_frame

static func _result_names(browser) -> Array:
	var names = []
	for i in browser.file_list.item_count:
		names.append(browser.file_list.get_item_path(i).trim_suffix("/").get_file())
	return names

static func _sorted(a:Array) -> Array:
	var b = a.duplicate()
	b.sort()
	return b


static func _make_fixture() -> String:
	var root = ProjectSettings.globalize_path("user://asset_browser_test/")
	_remove_dir(root)
	DirAccess.make_dir_recursive_absolute(root + "nested/deeper")
	var big = Image.create_empty(128, 64, false, Image.FORMAT_RGBA8)
	big.fill(Color.CORNFLOWER_BLUE)
	big.save_png(root + "big.png")
	var tiny = Image.create_empty(8, 8, false, Image.FORMAT_RGBA8)
	tiny.fill(Color.ORANGE)
	tiny.save_png(root + "tiny.png")
	_write(root + "broken.png", "not a png")
	_write(root + "icon.svg", '<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16"><rect width="16" height="16" fill="#fff"/></svg>')
	_write(root + "file2.txt", "two")
	_write(root + "file10.txt", "ten")
	_write(root + ".hidden.txt", "hidden")
	_write(root + "model.obj", "v 0 0 0\n")
	_write(root + "nested/deep.txt", "deep")
	_write(root + "nested/deeper/deepest.md", "# deepest")

	var wav = AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = 22050
	var samples = PackedByteArray()
	samples.resize(22050 * 2 * 10) # 10 s of silence. (wav.data.resize() would resize a copy.)
	wav.data = samples
	wav.save_to_wav(root + "tone.wav")

	var mesh_instance = MeshInstance3D.new()
	mesh_instance.mesh = BoxMesh.new()
	var doc = GLTFDocument.new()
	var state = GLTFState.new()
	doc.append_from_scene(mesh_instance, state)
	doc.write_to_filesystem(state, root + "box.glb")
	mesh_instance.free()
	return root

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
