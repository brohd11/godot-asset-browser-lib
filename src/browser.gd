#! namespace AssetBrowser class Browser
extends VBoxContainer

## Standalone file browser: toolbar (history, up, breadcrumbs), search bar, file grid/list and a
## preview panel. Inspired by EditorFS's filesystem_tab.gd, rebuilt without the editor: it browses
## absolute paths on disk and opens files with the OS.

const PathBar = preload("uid://bw2knsytgo0vu") #! resolve UIRuntime.PathBar
const GetFilesAsync = preload("uid://r6odl3pgmbp8") #! resolve UtilR.Files.GetFilesAsync
const Filter = preload("uid://d10l2rjus6c3k") #! resolve UtilR.Strings.Filter
const UEngine = preload("uid://d3ly5y4q2tx57") #! resolve UtilR.UEngine
const FileKinds = preload("res://addons/_lib/asset_browser/src/file_kinds.gd")
const FileList = preload("res://addons/_lib/asset_browser/src/file_list.gd")
const PlacesPanel = preload("res://addons/_lib/asset_browser/src/places_panel.gd")
const PreviewPanel = preload("res://addons/_lib/asset_browser/src/preview_panel.gd")
const SearchBar = preload("res://addons/_lib/asset_browser/src/search_bar.gd")
const Icons = preload("res://addons/_lib/asset_browser/src/icons/icons.gd")
const Popups = preload("res://addons/_lib/asset_browser/src/util/popups.gd")

const MAX_HISTORY = 50
## Search results past this are dropped; the item list slows down well before a million rows.
const MAX_RESULTS = 5000
## Selection settles this long before previewing, so arrowing through models doesn't load each.
const PREVIEW_DELAY = 0.08
const SEARCH_DIRS_PER_FRAME = 50
const DEFAULT_PLACES_WIDTH = 170
const DEFAULT_PREVIEW_WIDTH = 360
const DEFAULT_STACK_PREVIEW_HEIGHT = 240

enum MenuId {OPEN, REVEAL, COPY_PATH, OPEN_FOLDER, REFRESH, ADD_TO_PLACES}
enum PathBarMenuId {ADD_TO_PLACES, REVEAL, COPY_PATH}
enum ViewId {LIST, PREVIEW, PLACES, HIDDEN}
## View menu ids from here on belong to add_view_menu_toggle.
const HOST_VIEW_ID_START = 100

signal current_dir_changed(dir:String)
signal places_changed
## Right-click on files, before the menu shows: the host may add items to [param menu] (e.g. a
## submenu with its own id_pressed). Submenus added with add_submenu_node_item are freed on the next show.
signal context_menu_about_to_show(paths:PackedStringArray, menu:PopupMenu)

var current_dir:= ""
var selected_paths:= PackedStringArray()

var toolbar:HBoxContainer
var back_button:Button
var forward_button:Button
var up_button:Button
var path_bar:PathBar
var path_edit:LineEdit
var search_label:Label
var edit_path_button:Button
var view_menu_button:Button
var places_button:Button
var search_bar:SearchBar
var outer_split:HSplitContainer
var places_panel:PlacesPanel
var split:HSplitContainer
var file_list:FileList
var preview_panel:PreviewPanel

var _history:= PackedStringArray()
var _history_index:= -1

var _search_token:= 0
var _search_cache:= {} # root dir -> every path below it
var _scan:GetFilesAsync
var _scan_root:= ""
signal _scan_finished

var _preview_timer:Timer
var _pending_preview:= ""
var _pending_autoplay:= true
var _places_width:= DEFAULT_PLACES_WIDTH
var _side_panels:Array[Control] = [] # after file_list in the split, in order; the preview is first
var _panel_widths:= {} # side panel (or the stack) -> width to show it at (kept while hidden)
## Stacked mode: the side panels in one column, the preview at the bottom (set_panels_stacked).
var _stack:VSplitContainer
var _stacked:= false
var _stack_preview_height:= DEFAULT_STACK_PREVIEW_HEIGHT
var _context_menu:PopupMenu
var _path_bar_menu:PopupMenu
var _view_menu:PopupMenu
var _context_paths:= PackedStringArray()
var _path_bar_context_dir:= ""
var _host_view_toggles:Array = [] # [label, is_on:Callable, set_on:Callable]


func _init() -> void:
	Icons.register()

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build()
	_update_nav_buttons()
	_apply_places_width.call_deferred()
	_apply_panel_widths.call_deferred()

func _notification(what:int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_IN and is_instance_valid(file_list):
		file_list.refresh() # pick up files changed while away
		_search_cache.clear()
		if is_instance_valid(places_panel):
			places_panel.refresh_existence()


#region Navigation

## Shows [param path]'s folder; a file path also selects and previews the file.
## False when it doesn't exist.
func navigate_to(path:String, add_to_history:=true) -> bool:
	path = expand_path(path)
	var dir = path
	var select_file = ""
	if not dir.ends_with("/"):
		if DirAccess.dir_exists_absolute(dir):
			dir += "/"
		elif FileAccess.file_exists(dir):
			select_file = dir
			dir = _as_dir(dir.get_base_dir())
		else:
			return false
	if not DirAccess.dir_exists_absolute(dir):
		return false

	if search_bar.is_active():
		search_bar.clear()
	_end_search()

	current_dir = dir
	places_panel.set_current_dir(dir)
	file_list.set_current_dir(dir)
	_update_path_bar()
	if add_to_history:
		_add_to_history(dir)
	_update_nav_buttons()

	selected_paths = PackedStringArray()
	if select_file.is_empty():
		_queue_preview(dir)
	else:
		file_list.set_selected_paths([select_file], true)
		selected_paths = [select_file]
		_queue_preview(select_file)
	file_list.grab_focus()
	current_dir_changed.emit(dir)
	return true

func navigate_up() -> void:
	if current_dir.is_empty() or FileList.is_root_dir(current_dir):
		return
	var came_from = current_dir.trim_suffix("/")
	if navigate_to(_as_dir(came_from.get_base_dir())):
		file_list.set_selected_paths([came_from + "/"], true)

func history_back() -> void:
	if _history_index > 0:
		_history_index -= 1
		navigate_to(_history[_history_index], false)
		_update_nav_buttons()

func history_forward() -> void:
	if _history_index < _history.size() - 1:
		_history_index += 1
		navigate_to(_history[_history_index], false)
		_update_nav_buttons()

## "~" expands to the home folder; backslashes become slashes.
static func expand_path(path:String) -> String:
	path = path.strip_edges().replace("\\", "/")
	if path == "~" or path.begins_with("~/"):
		var home = OS.get_environment("HOME")
		if home.is_empty():
			home = OS.get_environment("USERPROFILE").replace("\\", "/")
		path = home.path_join(path.trim_prefix("~").trim_prefix("/")) if path != "~" else home
	return path

func _add_to_history(dir:String) -> void:
	if _history_index >= 0 and _history[_history_index] == dir:
		return
	if _history_index < _history.size() - 1:
		_history = _history.slice(0, _history_index + 1)
	_history.append(dir)
	if _history.size() > MAX_HISTORY:
		_history.remove_at(0)
	_history_index = _history.size() - 1

func _update_nav_buttons() -> void:
	back_button.disabled = _history_index <= 0
	forward_button.disabled = _history_index >= _history.size() - 1
	up_button.disabled = current_dir.is_empty() or FileList.is_root_dir(current_dir)
	back_button.tooltip_text = "Back" if back_button.disabled else "Back: %s" % _history[_history_index - 1]
	forward_button.tooltip_text = "Forward" if forward_button.disabled else "Forward: %s" % _history[_history_index + 1]

func _update_path_bar() -> void:
	path_bar.clear()
	var sections = _get_dir_sections(current_dir)
	for i in sections.size():
		var section_dir:String = sections[i]
		var label = section_dir if i == 0 else section_dir.trim_suffix("/").get_file()
		path_bar.add_section(label)
		path_bar.set_section_metadata(i, section_dir)
	if not sections.is_empty():
		path_bar.select_section(sections.size() - 1)
	path_edit.text = current_dir

## "/a/b/" -> ["/", "/a/", "/a/b/"]; "C:/a/" -> ["C:/", "C:/a/"].
static func _get_dir_sections(dir:String) -> PackedStringArray:
	var sections = PackedStringArray()
	var parts = dir.trim_suffix("/").split("/")
	var acc = ""
	for i in parts.size():
		acc += parts[i] + "/"
		if i == 0 or not parts[i].is_empty():
			sections.append(acc)
	return sections

static func _as_dir(path:String) -> String:
	return path if path.ends_with("/") else path + "/"

#endregion


#region Search

func _on_query_changed() -> void:
	if not search_bar.is_active():
		_end_search()
		return
	_search_token += 1
	var token = _search_token
	var root = current_dir
	var pool:PackedStringArray
	if search_bar.recursive:
		pool = await _get_recursive_listing(root)
	else:
		pool = FileList.get_paths_at_dir(root, file_list.show_hidden)
	if token != _search_token or root != current_dir:
		return # a newer query, or navigation, superseded this one
	var results = _filter_paths(pool)
	search_label.text = 'Searching "%s"%s' % [root, "" if search_bar.recursive else " (this folder)"]
	_show_search_label(true)
	file_list.set_search_results(root, results)

func _end_search() -> void:
	_search_token += 1
	if is_instance_valid(_scan):
		_scan.cancel()
	_search_cache.clear()
	_show_search_label(false)
	file_list.clear_search()

## Every file and folder below [param root], listed over several frames and cached per root.
func _get_recursive_listing(root:String) -> PackedStringArray:
	if _search_cache.has(root):
		return _search_cache[root]
	if is_instance_valid(_scan) and _scan_root == root:
		await _scan_finished # already listing it: share the result
		return _search_cache.get(root, PackedStringArray())
	if is_instance_valid(_scan):
		_scan.cancel()

	var scan = GetFilesAsync.open(root, func(): search_bar.set_busy(true))
	if scan == null:
		return PackedStringArray()
	scan.set_settings(true, [], file_list.show_hidden)
	_scan = scan
	_scan_root = root
	var found = await scan.get_files(SEARCH_DIRS_PER_FRAME)
	if _scan == scan:
		_scan = null
		search_bar.set_busy(false)
	if not scan.was_cancelled():
		_search_cache[root] = found
	_scan_finished.emit()
	return found

func _filter_paths(paths:PackedStringArray) -> PackedStringArray:
	var exts = search_bar.get_extensions()
	var category = search_bar.get_category()
	var words = search_bar.get_words()
	var pool = paths
	if not exts.is_empty() or category != "":
		pool = PackedStringArray()
		for path in paths:
			if path.ends_with("/"):
				continue
			if not exts.is_empty() and not path.get_extension().to_lower() in exts:
				continue
			if category != "" and FileKinds.get_filter_category(path) != category:
				continue
			pool.append(path)
	var results = pool if words.is_empty() else Filter.subsequence_sorted(pool, words, true)
	if results.size() > MAX_RESULTS:
		results = results.slice(0, MAX_RESULTS)
	return results

func _show_search_label(searching:bool) -> void:
	search_label.visible = searching
	if searching:
		path_bar.hide()
		path_edit.hide()
	else:
		path_bar.show()

#endregion


#region File list

func _on_left_clicked(path:String, paths:PackedStringArray) -> void:
	selected_paths = paths
	_queue_preview(path)

# Double-click / Enter: folders are browsed into; files are only opened on request (open_path).
func _on_activated(path:String) -> void:
	if path.ends_with("/"):
		navigate_to(path)

## Folders are browsed into; files open in their OS app.
func open_path(path:String) -> void:
	if path.ends_with("/"):
		navigate_to(path)
	else:
		OS.shell_open(path)

func _on_right_clicked(_path:String, paths:PackedStringArray) -> void:
	selected_paths = paths
	_show_context_menu(paths, false)

func _on_right_clicked_empty(dir:String) -> void:
	_show_context_menu([dir], true)

## [param allow_autoplay] false for re-showing (not selecting), so Autoplay doesn't fire.
func _queue_preview(path:String, allow_autoplay:=true) -> void:
	_pending_preview = path
	_pending_autoplay = allow_autoplay
	_preview_timer.start(PREVIEW_DELAY)

func _on_preview_timeout() -> void:
	if preview_panel.visible and not _pending_preview.is_empty():
		preview_panel.preview_file(_pending_preview, _pending_autoplay)

func _show_context_menu(paths:PackedStringArray, is_background:bool) -> void:
	_context_paths = paths
	_context_menu.clear(true) # frees last time's host submenus
	var first = paths[0] if not paths.is_empty() else ""
	if not is_background:
		_context_menu.add_icon_item(Icons.get_icon(&"ExternalLink"), "Open", MenuId.OPEN)
	_context_menu.add_icon_item(Icons.get_icon(&"Filesystem"), _reveal_label(), MenuId.REVEAL)
	_context_menu.add_icon_item(Icons.get_icon(&"ActionCopy"), "Copy Path" if paths.size() < 2 else "Copy Paths", MenuId.COPY_PATH)
	if is_background:
		if not current_dir.is_empty() and not places_panel.has_path(current_dir):
			_context_menu.add_separator()
			_context_menu.add_icon_item(Icons.get_icon(&"Add"), "Add Folder to Places", MenuId.ADD_TO_PLACES)
		_context_menu.add_separator()
		_context_menu.add_icon_item(Icons.get_icon(&"Reload"), "Refresh", MenuId.REFRESH)
	elif file_list.is_searching() and not first.ends_with("/"):
		_context_menu.add_icon_item(Icons.get_icon(&"Folder"), "Go to Folder", MenuId.OPEN_FOLDER)
	if not is_background:
		if _has_unbookmarked_folder(paths):
			_context_menu.add_icon_item(Icons.get_icon(&"Add"), "Add to Places", MenuId.ADD_TO_PLACES)
		context_menu_about_to_show.emit(paths, _context_menu)
	Popups.popup_menu_at_mouse(_context_menu, self)

func _has_unbookmarked_folder(paths:PackedStringArray) -> bool:
	for path in paths:
		if path.ends_with("/") and not places_panel.has_path(path):
			return true
	return false

func _on_context_menu_id(id:int) -> void:
	var paths = _context_paths
	if paths.is_empty():
		return
	match id:
		MenuId.OPEN:
			if paths.size() == 1:
				open_path(paths[0])
			else:
				for path in paths:
					if not path.ends_with("/"):
						OS.shell_open(path)
		MenuId.REVEAL:
			OS.shell_show_in_file_manager(paths[0], true)
		MenuId.COPY_PATH:
			DisplayServer.clipboard_set("\n".join(paths))
		MenuId.OPEN_FOLDER:
			navigate_to(paths[0])
		MenuId.REFRESH:
			file_list.refresh()
		MenuId.ADD_TO_PLACES:
			if places_panel.add_places(paths) > 0:
				set_places_visible(true)

func _on_path_bar_right_clicked(idx:int) -> void:
	var dir = str(path_bar.get_section_metadata(idx))
	if dir.is_empty():
		return
	_path_bar_context_dir = dir
	_path_bar_menu.clear()
	if not places_panel.has_path(dir):
		_path_bar_menu.add_icon_item(Icons.get_icon(&"Add"), "Add to Places", PathBarMenuId.ADD_TO_PLACES)
	_path_bar_menu.add_icon_item(Icons.get_icon(&"Filesystem"), _reveal_label(), PathBarMenuId.REVEAL)
	_path_bar_menu.add_icon_item(Icons.get_icon(&"ActionCopy"), "Copy Path", PathBarMenuId.COPY_PATH)
	Popups.popup_menu_at_mouse(_path_bar_menu, self)

func _on_path_bar_menu_id(id:int) -> void:
	if _path_bar_context_dir.is_empty():
		return
	match id:
		PathBarMenuId.ADD_TO_PLACES:
			if places_panel.add_place(_path_bar_context_dir):
				set_places_visible(true)
		PathBarMenuId.REVEAL:
			OS.shell_show_in_file_manager(_path_bar_context_dir, true)
		PathBarMenuId.COPY_PATH:
			DisplayServer.clipboard_set(_path_bar_context_dir)

static func _reveal_label() -> String:
	match OS.get_name():
		"macOS": return "Reveal in Finder"
		"Windows": return "Show in Explorer"
	return "Show in File Manager"

#endregion


#region View

func set_display_as_list(as_list:bool) -> void:
	file_list.set_display_as_list(as_list)

## Dotfiles in the listing and in searches.
func set_show_hidden(shown:bool) -> void:
	if shown == file_list.show_hidden:
		return
	file_list.show_hidden = shown
	_search_cache.clear()
	file_list.refresh() # re-lists, keeping the selection
	if search_bar.is_active():
		_on_query_changed()

func set_preview_visible(shown:bool) -> void:
	set_panel_visible(preview_panel, shown)
	if shown:
		_refresh_preview()
	else:
		preview_panel.clear()

func set_places_visible(shown:bool) -> void:
	if not shown and places_panel.visible and places_panel.size.x > 0:
		_places_width = int(places_panel.size.x)
	places_panel.visible = shown
	places_button.set_pressed_no_signal(shown)
	_apply_places_width.call_deferred()

func get_places_width() -> int:
	if places_panel.visible and places_panel.size.x > 0:
		return int(places_panel.size.x)
	return _places_width

func set_places_width(width:int) -> void:
	_places_width = width
	_apply_places_width.call_deferred()

func _remember_places_width() -> void:
	if places_panel.visible and places_panel.size.x > 0:
		_places_width = int(places_panel.size.x)

func _apply_places_width() -> void:
	if not places_panel.visible or outer_split.size.x <= 0:
		return
	var separation = outer_split.get_theme_constant(&"separation")
	var min_width = int(places_panel.get_combined_minimum_size().x)
	var max_width = maxi(min_width, int(outer_split.size.x - split.get_combined_minimum_size().x) - separation)
	outer_split.split_offset = clampi(_places_width, min_width, max_width)

# Shows the selection (or the folder) again, e.g. after the preview was hidden or re-parented.
func _refresh_preview() -> void:
	if not preview_panel.visible:
		return
	preview_panel.active_preview_path = ""
	_queue_preview(selected_paths[0] if not selected_paths.is_empty() else current_dir, false)

func get_state() -> Dictionary:
	return {
		"display_as_list": file_list.display_as_list,
		"preview_visible": preview_panel.visible,
		"preview_width": get_panel_width(preview_panel),
		"places_visible": places_panel.visible,
		"places_width": get_places_width(),
		"places": places_panel.get_places(),
		"search_recursive": search_bar.recursive,
		"show_hidden": file_list.show_hidden,
		"audio_autoplay": preview_panel.audio_autoplay,
		"audio_loop": preview_panel.audio_loop,
		"panels_stacked": _stacked,
		"stack_width": get_panel_width(_stack),
		"stack_preview_height": _get_stack_preview_height(),
	}

func set_state(state:Dictionary) -> void:
	set_display_as_list(bool(state.get("display_as_list", false)))
	set_panel_width(preview_panel, int(state.get("preview_width", DEFAULT_PREVIEW_WIDTH)))
	if state.has("places") and state.places is Array:
		places_panel.set_places(state.places)
	set_places_visible(bool(state.get("places_visible", true)))
	set_places_width(int(state.get("places_width", DEFAULT_PLACES_WIDTH)))
	search_bar.recursive = bool(state.get("search_recursive", true))
	set_preview_visible(bool(state.get("preview_visible", true)))
	set_show_hidden(bool(state.get("show_hidden", false)))
	preview_panel.audio_autoplay = bool(state.get("audio_autoplay", false))
	preview_panel.audio_loop = bool(state.get("audio_loop", false))
	if state.has("stack_width"):
		set_panel_width(_stack, int(state.stack_width))
	_stack_preview_height = int(state.get("stack_preview_height", DEFAULT_STACK_PREVIEW_HEIGHT))
	set_panels_stacked(bool(state.get("panels_stacked", false)))

func _on_view_menu_pressed() -> void:
	_view_menu.clear()
	_view_menu.add_check_item("List View", ViewId.LIST)
	_view_menu.set_item_checked(_view_menu.item_count - 1, file_list.display_as_list)
	_view_menu.add_check_item("Show Places", ViewId.PLACES)
	_view_menu.set_item_checked(_view_menu.item_count - 1, places_panel.visible)
	_view_menu.add_check_item("Show Preview", ViewId.PREVIEW)
	_view_menu.set_item_checked(_view_menu.item_count - 1, preview_panel.visible)
	_view_menu.add_check_item("Show Hidden Files", ViewId.HIDDEN)
	_view_menu.set_item_checked(_view_menu.item_count - 1, file_list.show_hidden)
	_view_menu.set_item_shortcut(_view_menu.item_count - 1, _hidden_files_shortcut(), true)
	for i in _host_view_toggles.size():
		if i == 0:
			_view_menu.add_separator()
		_view_menu.add_check_item(_host_view_toggles[i][0], HOST_VIEW_ID_START + i)
		_view_menu.set_item_checked(_view_menu.item_count - 1, _host_view_toggles[i][1].call())
	var button_rect = view_menu_button.get_screen_transform() * Rect2(Vector2.ZERO, view_menu_button.size)
	Popups.popup_menu_at(_view_menu, self, Vector2(button_rect.end.x - _view_menu.get_contents_minimum_size().x * get_window().content_scale_factor, button_rect.end.y))

func _on_view_menu_id(id:int) -> void:
	match id:
		ViewId.LIST: set_display_as_list(not file_list.display_as_list)
		ViewId.PLACES: set_places_visible(not places_panel.visible)
		ViewId.PREVIEW: set_preview_visible(not preview_panel.visible)
		ViewId.HIDDEN: set_show_hidden(not file_list.show_hidden)
		_:
			var toggle_index = id - HOST_VIEW_ID_START
			if toggle_index >= 0 and toggle_index < _host_view_toggles.size():
				var toggle = _host_view_toggles[toggle_index]
				toggle[2].call(not toggle[1].call())

## Adds a checkable item to the ☰ menu: [param is_on] () -> bool, [param set_on] (bool) -> void.
func add_view_menu_toggle(label:String, is_on:Callable, set_on:Callable) -> void:
	_host_view_toggles.append([label, is_on, set_on])

## Shows [param path] in the preview panel, e.g. a file selected in another list.
func preview_path(path:String) -> void:
	_queue_preview(path)

static func _hidden_files_shortcut() -> Shortcut:
	var key = InputEventKey.new()
	key.keycode = KEY_PERIOD
	key.shift_pressed = true
	key.command_or_control_autoremap = true
	var shortcut = Shortcut.new()
	shortcut.events = [key]
	return shortcut

#region Side panels

## Adds [param control] as a fixed-width pane at the right of the split (after the preview), so
## it shares the row under the toolbar and search bar instead of squeezing them.
func add_side_panel(control:Control, default_width:int) -> void:
	control.size_flags_horizontal = Control.SIZE_FILL
	_side_panels.append(control)
	_panel_widths[control] = default_width
	if _stacked:
		_stack.add_child(control)
		_stack.move_child(preview_panel, -1) # the preview stays at the bottom
		control.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_update_stack_visibility()
	else:
		split.add_child(control)
	_apply_panel_widths.call_deferred()

## Shows or hides a side panel (the preview included), keeping its width for next time.
func set_panel_visible(control:Control, shown:bool) -> void:
	if not shown and control.visible and control.get_parent() == split and control.size.x > 0:
		_panel_widths[control] = int(control.size.x)
	control.visible = shown
	_update_stack_visibility()
	_apply_panel_widths.call_deferred()

## Its side-by-side width (also while hidden or stacked); for the stack, the stack's.
func get_panel_width(control:Control) -> int:
	if control.get_parent() == split and control.visible and control.size.x > 0:
		return int(control.size.x)
	return int(_panel_widths.get(control, 0))

func set_panel_width(control:Control, width:int) -> void:
	_panel_widths[control] = width
	_apply_panel_widths.call_deferred()

func is_panels_stacked() -> bool:
	return _stacked

## Stacked: the side panels share one column, the others on top and the preview at the bottom,
## so a preview that needs little room doesn't take a full-height column. Each panel keeps its
## side-by-side width for when they're unstacked.
func set_panels_stacked(stacked:bool) -> void:
	if stacked == _stacked:
		return
	_remember_panel_widths()
	if stacked:
		if not _panel_widths.has(_stack):
			var widest = 0
			for panel in _side_panels:
				widest = maxi(widest, int(_panel_widths.get(panel, 0)))
			_panel_widths[_stack] = widest
		var members = _side_panels.filter(func(panel): return panel != preview_panel)
		members.append(preview_panel)
		for panel in members:
			split.remove_child(panel)
			_stack.add_child(panel)
			panel.size_flags_vertical = Control.SIZE_FILL if panel == preview_panel else Control.SIZE_EXPAND_FILL
	else:
		for panel in _side_panels:
			_stack.remove_child(panel)
			split.add_child(panel)
			panel.size_flags_vertical = Control.SIZE_FILL
	_stacked = stacked
	_update_stack_visibility()
	_refresh_preview() # leaving the tree stopped audio and cleared the viewer
	_apply_panel_widths.call_deferred()

func _update_stack_visibility() -> void:
	_stack.visible = _stacked and _side_panels.any(func(panel): return panel.visible)

func _main_side_panels() -> Array:
	return [_stack] if _stacked else _side_panels

func _get_stack_preview_height() -> int:
	if _stacked and preview_panel.visible and preview_panel.size.y > 0 and _stack_visible_count() > 1:
		return int(preview_panel.size.y)
	return _stack_preview_height

func _stack_visible_count() -> int:
	return _stack.get_children().filter(func(child): return child is Control and child.visible).size()

func _remember_panel_widths() -> void:
	for panel in _main_side_panels():
		if panel.visible and panel.size.x > 0:
			_panel_widths[panel] = int(panel.size.x)

func _remember_stack_height() -> void:
	_stack_preview_height = _get_stack_preview_height()

# In the stack the preview is the fixed child after the expander(s): its height is -offset of the
# dragger above it; any other draggers stay at their defaults.
func _apply_stack_height() -> void:
	if not _stacked or _stack.size.y <= 0:
		return
	var shown = _stack.get_children().filter(func(child): return child is Control and child.visible)
	if shown.size() < 2:
		return
	var offsets = PackedInt32Array()
	offsets.resize(shown.size() - 1)
	offsets.fill(0)
	if shown.back() == preview_panel:
		var separation = _stack.get_theme_constant(&"separation")
		var others = 0
		for child in shown:
			if child != preview_panel:
				others += int(child.get_combined_minimum_size().y) + separation
		var most = maxi(int(preview_panel.get_combined_minimum_size().y), int(_stack.size.y) - others)
		offsets[offsets.size() - 1] = -clampi(_stack_preview_height, int(preview_panel.get_combined_minimum_size().y), most)
	_stack.split_offsets = offsets

# Panels are fixed children after the only expander (the list), so every dragger's default sits at
# the far right and its offset is minus everything right of it: the panel widths from there on,
# plus the separations between them. Hidden panels take no dragger slot.
# (vault: godot/split-container-multi-offsets.md)
func _apply_panel_widths() -> void:
	_apply_stack_height()
	var shown = _main_side_panels().filter(func(panel): return panel.visible)
	if shown.is_empty() or split.size.x <= 0:
		return
	var separation = split.get_theme_constant(&"separation")
	var widths = []
	var total = 0
	for panel in shown:
		var width = maxi(int(_panel_widths.get(panel, 0)), int(panel.get_combined_minimum_size().x))
		widths.append(width)
		total += width
	# Leave the list its minimum: shrink the panels proportionally, never below their own minimum.
	var room = int(split.size.x - file_list.get_combined_minimum_size().x) - separation * shown.size()
	if total > room and total > 0:
		for i in widths.size():
			widths[i] = maxi(int(widths[i] * float(room) / total), int(shown[i].get_combined_minimum_size().x))
	var offsets = PackedInt32Array()
	offsets.resize(shown.size())
	var tail = 0
	for i in range(shown.size() - 1, -1, -1):
		tail += widths[i] + (separation if i < shown.size() - 1 else 0)
		offsets[i] = -tail
	split.split_offsets = offsets

#endregion

#endregion


func _shortcut_input(event:InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var key:InputEventKey = event
	var cmd = key.is_command_or_control_pressed()
	var handled = true
	if cmd and key.keycode == KEY_F:
		search_bar.focus()
	elif cmd and key.shift_pressed and key.keycode == KEY_PERIOD:
		set_show_hidden(not file_list.show_hidden)
	elif cmd and key.keycode == KEY_L:
		_edit_path(true)
	elif (key.alt_pressed and key.keycode == KEY_LEFT) or (cmd and key.keycode == KEY_BRACKETLEFT):
		history_back()
	elif (key.alt_pressed and key.keycode == KEY_RIGHT) or (cmd and key.keycode == KEY_BRACKETRIGHT):
		history_forward()
	elif cmd and key.keycode == KEY_UP:
		navigate_up()
	elif cmd and key.keycode == KEY_DOWN and selected_paths.size() == 1:
		open_path(selected_paths[0])
	else:
		handled = false
	if handled:
		get_viewport().set_input_as_handled()

func _edit_path(editing:bool) -> void:
	if search_label.visible:
		return
	path_bar.visible = not editing
	path_edit.visible = editing
	if editing:
		path_edit.text = current_dir
		path_edit.grab_focus()
		path_edit.select_all()

# The breadcrumb buttons are taller than the path LineEdit and the search label; keep the row at
# their height so it doesn't jump when they swap in.
func _hold_toolbar_height() -> void:
	if not path_bar.visible or path_bar.get_section_count() == 0:
		return
	var height = path_bar.get_combined_minimum_size().y
	if height > toolbar.custom_minimum_size.y:
		toolbar.custom_minimum_size.y = height

func _on_path_submitted(text:String) -> void:
	if navigate_to(text):
		_edit_path(false)
	else:
		path_edit.modulate = Color(1, 0.5, 0.5)
		get_tree().create_timer(0.4).timeout.connect(func(): path_edit.modulate = Color.WHITE)


func _build() -> void:
	var ui_scale = UEngine.get_ui_scale()

	toolbar = HBoxContainer.new()
	add_child(toolbar)
	back_button = _flat_button(&"Back", history_back, "Back")
	toolbar.add_child(back_button)
	forward_button = _flat_button(&"Forward", history_forward, "Forward")
	toolbar.add_child(forward_button)
	up_button = _flat_button(&"MoveUp", navigate_up, "Up one folder.")
	toolbar.add_child(up_button)

	path_bar = PathBar.new()
	path_bar.show_arrows = true
	path_bar.arrow_icon = Icons.get_icon(&"PageNext")
	path_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	toolbar.add_child(path_bar)
	path_bar.section_pressed.connect(func(idx): navigate_to(path_bar.get_section_metadata(idx)))
	path_bar.section_right_clicked.connect(_on_path_bar_right_clicked)
	path_bar.resized.connect(_hold_toolbar_height)

	path_edit = LineEdit.new()
	path_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	path_edit.hide()
	toolbar.add_child(path_edit)
	path_edit.text_submitted.connect(_on_path_submitted)
	path_edit.focus_exited.connect(_edit_path.bind(false))
	path_edit.gui_input.connect(func(e):
		if e is InputEventKey and e.pressed and e.keycode == KEY_ESCAPE:
			_edit_path(false)
			path_edit.accept_event())

	search_label = Label.new()
	search_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	search_label.clip_text = true
	search_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	search_label.hide()
	toolbar.add_child(search_label)

	edit_path_button = _flat_button(&"Edit", _edit_path.bind(true), "Type a path (Ctrl/Cmd+L).")
	toolbar.add_child(edit_path_button)
	view_menu_button = _flat_button(&"TripleBar", _on_view_menu_pressed, "View options")
	toolbar.add_child(view_menu_button)

	var search_row = HBoxContainer.new()
	add_child(search_row)
	places_button = _flat_button(&"Panels2", Callable(), "Toggle Places sidebar.")
	places_button.toggle_mode = true
	places_button.button_pressed = true
	places_button.toggled.connect(set_places_visible)
	search_row.add_child(places_button)
	search_row.add_child(VSeparator.new())
	search_bar = SearchBar.new()
	search_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	search_row.add_child(search_bar)
	search_bar.query_changed.connect(_on_query_changed)

	outer_split = HSplitContainer.new()
	outer_split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(outer_split)
	outer_split.drag_ended.connect(_remember_places_width)
	outer_split.resized.connect(_apply_places_width)

	places_panel = PlacesPanel.new()
	places_panel.size_flags_horizontal = Control.SIZE_FILL
	places_panel.custom_minimum_size = Vector2(120, 0) * ui_scale
	places_panel.set_places(PlacesPanel.default_places())
	outer_split.add_child(places_panel)
	places_panel.place_selected.connect(navigate_to)
	places_panel.add_current_requested.connect(func(): places_panel.add_place(current_dir))
	places_panel.places_changed.connect(func():
		places_panel.set_current_dir(current_dir)
		places_changed.emit())

	split = HSplitContainer.new()
	split.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer_split.add_child(split)
	split.resized.connect(_apply_panel_widths)

	file_list = FileList.new()
	file_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	file_list.custom_minimum_size = Vector2(160, 120) * ui_scale
	split.add_child(file_list)
	file_list.left_clicked.connect(_on_left_clicked)
	file_list.double_clicked.connect(_on_activated)
	file_list.right_clicked.connect(_on_right_clicked)
	file_list.right_clicked_empty.connect(_on_right_clicked_empty)
	file_list.navigate_up.connect(navigate_up)

	preview_panel = PreviewPanel.new()
	preview_panel.size_flags_horizontal = Control.SIZE_FILL
	preview_panel.custom_minimum_size = Vector2(200, 0) * ui_scale
	add_side_panel(preview_panel, DEFAULT_PREVIEW_WIDTH)
	_stack = VSplitContainer.new()
	_stack.size_flags_horizontal = Control.SIZE_FILL
	_stack.hide()
	split.add_child(_stack)
	_stack.drag_ended.connect(_remember_stack_height)
	_stack.resized.connect(_apply_stack_height)
	preview_panel.open_requested.connect(OS.shell_open)
	preview_panel.navigate_requested.connect(navigate_to)
	split.drag_ended.connect(_remember_panel_widths)

	_preview_timer = Timer.new()
	_preview_timer.one_shot = true
	add_child(_preview_timer)
	_preview_timer.timeout.connect(_on_preview_timeout)

	_context_menu = PopupMenu.new()
	add_child(_context_menu)
	_context_menu.id_pressed.connect(_on_context_menu_id)

	_path_bar_menu = PopupMenu.new()
	add_child(_path_bar_menu)
	_path_bar_menu.id_pressed.connect(_on_path_bar_menu_id)

	_view_menu = PopupMenu.new()
	add_child(_view_menu)
	_view_menu.id_pressed.connect(_on_view_menu_id)

static func _flat_button(icon_name:StringName, callable:Callable, tooltip:String) -> Button:
	var button = Button.new()
	button.icon = Icons.get_icon(icon_name)
	button.theme_type_variation = &"FlatButton"
	button.focus_mode = Control.FOCUS_NONE
	button.tooltip_text = tooltip
	if callable.is_valid():
		button.pressed.connect(callable)
	return button
