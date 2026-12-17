#! namespace AssetBrowser class FileList
extends ItemList

## Grid or list of one folder's contents, or of search results. Ported from EditorFS's
## filesystem_item_list.gd (its non-res branch), with the editor dock coupling removed: paths
## are absolute, icons come from UIRuntime.Icons and image thumbnails from a ThumbnailCache.

const UFile = preload("uid://bqfy5cvhth0m1") #! resolve UtilR.Files.UFile
const UEngine = preload("uid://d3ly5y4q2tx57") #! resolve UtilR.UEngine
const AltLineColor = preload("uid://c8aj4ewv3q553") #! resolve UtilR.Nodes.ItemLists.AltLineColor
const FileKinds = preload("res://addons/_lib/asset_browser/src/file_kinds.gd")
const Icons = preload("res://addons/_lib/asset_browser/src/icons/icons.gd")
const ThumbnailCache = preload("res://addons/_lib/asset_browser/src/thumbnail_cache.gd")

const PARENT_ROW_TEXT = ".."
const GRID_ICON = 64
const LIST_ICON = 16
const GRID_COLUMN = 96

signal left_clicked(path:String, selected_paths:PackedStringArray)
signal right_clicked(path:String, selected_paths:PackedStringArray)
## Right click on empty space; [param dir] is the folder shown.
signal right_clicked_empty(dir:String)
signal double_clicked(path:String)
signal navigate_up
## Delete or Backspace in a fixed list (set_fixed_paths), e.g. to remove from a collection.
signal delete_requested(selected_paths:PackedStringArray)

## Drag-data type for files dragged out of a list: {"type": DRAG_TYPE, "files": [...], "from": list}.
const DRAG_TYPE = "files"

var display_as_list:= false
var draw_alternate_line_colors:= true
var show_hidden:= false
var folder_color:= Color(0.53, 0.72, 0.97)

var thumbnails:ThumbnailCache
## func(paths:PackedStringArray) -> void. Set to accept files dropped from other lists.
var drop_handler:Callable

var _current_dir:= ""
var _current_paths:= PackedStringArray()
var _searching:= false
var _search_root:= ""
var _search_results:= PackedStringArray()
var _fixed:= false
var _fixed_paths:= PackedStringArray()
var _index_by_path:= {}
var _type_icons:= {} # item index -> small type icon drawn over grid items
var _ui_scale:= 1.0


func _ready() -> void:
	_ui_scale = UEngine.get_ui_scale()
	allow_reselect = true
	select_mode = ItemList.SELECT_MULTI
	same_column_width = true
	tooltip_text = " " # non-empty, so _make_custom_tooltip runs for rows without a tooltip
	if thumbnails == null:
		thumbnails = ThumbnailCache.new()
		add_child(thumbnails)
	thumbnails.thumb_size = int(GRID_ICON * _ui_scale)
	thumbnails.thumbnail_ready.connect(_on_thumbnail_ready)

	multi_selected.connect(_on_multi_selected)
	item_clicked.connect(_on_item_clicked)
	item_activated.connect(_on_item_activated)
	empty_clicked.connect(_on_empty_clicked)
	_apply_display_settings()


#region Contents

func get_current_dir() -> String:
	return _current_dir

func is_searching() -> bool:
	return _searching

func set_current_dir(dir:String) -> void:
	_fixed = false
	_current_dir = dir
	_current_paths = get_paths_at_dir(dir, show_hidden)
	if not _searching:
		_rebuild(PackedStringArray())

## Re-reads the folder and rebuilds only if its listing changed (e.g. on window focus).
func refresh() -> void:
	if _current_dir.is_empty():
		return
	var paths = get_paths_at_dir(_current_dir, show_hidden)
	if paths == _current_paths:
		return
	_current_paths = paths
	if not _searching:
		_rebuild(get_selected_paths())

func set_search_results(search_root:String, paths:PackedStringArray) -> void:
	_searching = true
	_search_root = search_root
	_search_results = paths
	_rebuild(get_selected_paths())

func clear_search() -> void:
	if not _searching:
		return
	_searching = false
	_search_results = PackedStringArray()
	_rebuild(get_selected_paths())

## Shows exactly [param paths] (any folders), with no ".." row: for collections. Missing files
## show a broken icon. Leaves folder mode until set_current_dir is called.
func set_fixed_paths(paths:PackedStringArray) -> void:
	_fixed = true
	_fixed_paths = paths
	_rebuild(get_selected_paths())

func is_fixed() -> bool:
	return _fixed

func set_display_as_list(as_list:bool) -> void:
	if as_list == display_as_list:
		return
	display_as_list = as_list
	_apply_display_settings()
	_rebuild(get_selected_paths())

## Folders first, each group in natural, case-insensitive order. Folders end with "/".
static func get_paths_at_dir(dir:String, include_hidden:=false) -> PackedStringArray:
	var contents = UFile.get_dir_contents(dir, true, include_hidden)
	var dirs:Array = Array(contents.dirs)
	var files:Array = Array(contents.files)
	var by_name = func(a:String, b:String): return a.naturalnocasecmp_to(b) < 0
	dirs.sort_custom(by_name)
	files.sort_custom(by_name)
	return PackedStringArray(dirs + files)

static func is_root_dir(dir:String) -> bool:
	return dir == "/" or dir.ends_with(":/") or dir.ends_with("://")

#endregion


#region Selection

func get_selected_paths() -> PackedStringArray:
	var paths = PackedStringArray()
	for idx in get_selected_items():
		paths.append(get_item_path(idx))
	return paths

func set_selected_paths(paths:PackedStringArray, ensure_visible:=false) -> void:
	deselect_all()
	var first = -1
	for path in paths:
		var idx = _index_by_path.get(path, -1)
		if idx < 0:
			continue
		select(idx, false)
		if first < 0:
			first = idx
	if ensure_visible and first >= 0:
		ensure_current_is_visible.call_deferred()

func get_item_path(idx:int) -> String:
	return get_item_metadata(idx)

#endregion


func _apply_display_settings() -> void:
	if display_as_list:
		wraparound_items = false
		max_text_lines = 1
		max_columns = 1
		fixed_column_width = 0
		icon_mode = ItemList.ICON_MODE_LEFT
		fixed_icon_size = Vector2i.ONE * int(LIST_ICON * _ui_scale)
	else:
		wraparound_items = true
		max_text_lines = 2
		max_columns = 0
		fixed_column_width = int(GRID_COLUMN * _ui_scale)
		icon_mode = ItemList.ICON_MODE_TOP
		fixed_icon_size = Vector2i.ONE * int(GRID_ICON * _ui_scale)

func _rebuild(reselect:PackedStringArray) -> void:
	clear()
	_index_by_path.clear()
	_type_icons.clear()
	if is_instance_valid(thumbnails):
		thumbnails.cancel_pending()

	if not _fixed and not _searching and not _current_dir.is_empty() and not is_root_dir(_current_dir):
		var folder_icon = _folder_icon()
		var idx = add_item(PARENT_ROW_TEXT, folder_icon, false)
		set_item_metadata(idx, _current_dir) # activating the row whose path is the current dir goes up
		set_item_icon_modulate(idx, folder_color)
		set_item_tooltip_enabled(idx, false)

	var paths = _fixed_paths if _fixed else (_search_results if _searching else _current_paths)
	for path in paths:
		_add_path_item(path)

	set_selected_paths(reselect)
	queue_redraw()

func _add_path_item(path:String) -> void:
	var is_dir = path.ends_with("/")
	var text = path.trim_suffix("/").get_file()
	if _searching and display_as_list and path.begins_with(_search_root):
		text = path.trim_prefix(_search_root).trim_suffix("/")

	var icon:Texture2D
	if is_dir:
		icon = _folder_icon()
	else:
		if FileKinds.is_image(path) and is_instance_valid(thumbnails):
			icon = thumbnails.request(path)
		if icon == null:
			icon = Icons.get_icon(&"FileBigThumb") if not display_as_list else _type_icon(path)

	var missing = _fixed and not is_dir and not FileAccess.file_exists(path)
	if missing:
		icon = Icons.get_icon(&"FileBroken")

	var idx = add_item(text, icon)
	set_item_metadata(idx, path)
	set_item_tooltip(idx, path)
	_index_by_path[path] = idx
	if missing:
		set_item_custom_fg_color(idx, Color(1, 1, 1, 0.45))
		set_item_icon_modulate(idx, Color(1, 1, 1, 0.45))
	elif is_dir:
		set_item_icon_modulate(idx, folder_color)
	elif not display_as_list:
		_type_icons[idx] = _type_icon(path)

func _folder_icon() -> Texture2D:
	return Icons.get_icon(&"Folder" if display_as_list else &"FolderBigThumb")

func _type_icon(path:String) -> Texture2D:
	return Icons.get_icon(FileKinds.get_icon_name(path))

func _on_thumbnail_ready(path:String, texture:Texture2D) -> void:
	var idx = _index_by_path.get(path, -1)
	if idx >= 0 and idx < item_count and get_item_metadata(idx) == path:
		set_item_icon(idx, texture)


func _draw() -> void:
	var scroll = Vector2(get_h_scroll_bar().value, get_v_scroll_bar().value)
	if display_as_list:
		if draw_alternate_line_colors:
			AltLineColor.draw_lines(self)
	else:
		var visible_rect = Rect2(Vector2.ZERO, size)
		var icon_size = Vector2.ONE * LIST_ICON * _ui_scale
		var margin = Vector2.ONE * 4 * _ui_scale
		for idx in _type_icons:
			var rect = get_item_rect(idx, false)
			rect.position -= scroll
			if not visible_rect.intersects(rect):
				continue
			var icon:Texture2D = _type_icons[idx]
			if icon != null:
				draw_texture_rect(icon, Rect2(rect.position + margin, icon_size), false)

	var count = _index_by_path.size()
	var text = "%s item%s" % [count, "" if count == 1 else "s"]
	var font = get_theme_default_font()
	var font_size = get_theme_default_font_size()
	var text_size = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	var pos = size - text_size - Vector2.ONE * 6 * _ui_scale
	pos.y += font.get_ascent(font_size)
	draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color(1, 1, 1, 0.6))


func _make_custom_tooltip(_for_text:String) -> Object:
	var idx = get_item_at_position(get_local_mouse_position(), true)
	if idx < 0 or not is_item_tooltip_enabled(idx):
		return null
	var path = get_item_path(idx)
	var lines = PackedStringArray([path.trim_suffix("/").get_file(), FileKinds.describe(path)])
	if not path.ends_with("/"):
		var file = FileAccess.open(path, FileAccess.READ)
		if file != null:
			lines.append(String.humanize_size(file.get_length()))
	var mtime = FileAccess.get_modified_time(path.trim_suffix("/"))
	if mtime > 0:
		lines.append("Modified: %s" % Time.get_datetime_string_from_unix_time(mtime, true))
	lines.append(path)
	var label = Label.new()
	label.text = "\n".join(lines)
	return label


func _gui_input(event:InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if _fixed and (event.keycode == KEY_DELETE or event.keycode == KEY_BACKSPACE):
			if not get_selected_items().is_empty():
				delete_requested.emit(get_selected_paths())
			accept_event()
		elif event.keycode == KEY_BACKSPACE and not _searching:
			navigate_up.emit()
			accept_event()


func _get_drag_data(at_position:Vector2) -> Variant:
	var paths = get_drag_paths(at_position)
	if paths.is_empty():
		return null
	var label = Label.new()
	label.text = paths[0].trim_suffix("/").get_file() if paths.size() == 1 else "%d files" % paths.size()
	set_drag_preview(label)
	return {"type": DRAG_TYPE, "files": paths, "from": self}

func _can_drop_data(_at_position:Vector2, data:Variant) -> bool:
	return drop_handler.is_valid() and is_drop_data(data) and data.get("from") != self

func _drop_data(_at_position:Vector2, data:Variant) -> void:
	drop_handler.call(PackedStringArray(data.files))

## What a drag starting at [param at_position] carries: the selection, or the item under the
## pointer when it isn't selected.
func get_drag_paths(at_position:Vector2) -> PackedStringArray:
	var paths = get_selected_paths()
	var idx = get_item_at_position(at_position, true)
	if idx >= 0 and is_item_selectable(idx) and not get_item_path(idx) in paths:
		paths = PackedStringArray([get_item_path(idx)])
	return paths

## True for file drags from a FileList (or anything using the same shape).
static func is_drop_data(data:Variant) -> bool:
	return data is Dictionary and data.get("type") == DRAG_TYPE and not Array(data.get("files", [])).is_empty()

func _on_multi_selected(idx:int, selected:bool) -> void:
	if selected and is_item_selectable(idx): # ItemList reports clicks on the ".." row too
		left_clicked.emit(get_item_path(idx), get_selected_paths())

func _on_item_clicked(idx:int, _at_position:Vector2, mouse_button_index:int) -> void:
	if mouse_button_index != MOUSE_BUTTON_RIGHT or not is_item_selectable(idx):
		return
	if not is_selected(idx):
		select(idx)
	right_clicked.emit(get_item_path(idx), get_selected_paths())

func _on_empty_clicked(_at_position:Vector2, mouse_button_index:int) -> void:
	if mouse_button_index == MOUSE_BUTTON_LEFT or mouse_button_index == MOUSE_BUTTON_RIGHT:
		deselect_all()
	if mouse_button_index == MOUSE_BUTTON_RIGHT and not _current_dir.is_empty():
		right_clicked_empty.emit(_current_dir)

func _on_item_activated(idx:int) -> void:
	var path = get_item_path(idx)
	if path == _current_dir and not _searching:
		navigate_up.emit()
	else:
		double_clicked.emit(path)
