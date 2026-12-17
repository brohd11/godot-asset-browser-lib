#! namespace AssetBrowser class PlacesPanel
extends VBoxContainer

## Single-list folder bookmarks sidebar, modeled on EditorFS's FileSystemPlaces without the
## editor coupling. Clicking a place navigates to it; folders can be dropped from a FileList or
## added with the "+" button, reordered by dragging, and renamed or removed from the context menu.

const UEngine = preload("uid://d3ly5y4q2tx57") #! resolve UtilR.UEngine
const AltLineColor = preload("uid://c8aj4ewv3q553") #! resolve UtilR.Nodes.ItemLists.AltLineColor
const FileList = preload("res://addons/_lib/asset_browser/src/file_list.gd")
const Icons = preload("res://addons/_lib/asset_browser/src/icons/icons.gd")
const Popups = preload("res://addons/_lib/asset_browser/src/util/popups.gd")

const DRAG_TYPE = "asset_browser_place"
const ICON_SIZE = 16

enum MenuId {RENAME, REMOVE, REVEAL, COPY_PATH}

signal place_selected(path:String)
signal places_changed
signal add_current_requested

var folder_color:= Color(0.53, 0.72, 0.97)

var header:HBoxContainer
var title_label:Label
var add_button:Button
var item_list:ItemList
var empty_label:Label

var _entries:Array[Dictionary] = [] # [{"name": String, "path": String}]
var _current_dir:= ""
var _context_menu:PopupMenu
var _context_index:= -1
var _drop_hovered:= false
var _ui_scale:= 1.0


func _init() -> void:
	Icons.register()

func _ready() -> void:
	_ui_scale = UEngine.get_ui_scale()

	header = HBoxContainer.new()
	add_child(header)

	title_label = Label.new()
	title_label.text = "Places"
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_label.clip_text = true
	header.add_child(title_label)

	add_button = Button.new()
	add_button.icon = Icons.get_icon(&"Add")
	add_button.theme_type_variation = &"FlatButton"
	add_button.focus_mode = Control.FOCUS_NONE
	add_button.tooltip_text = "Add current folder to Places"
	add_button.pressed.connect(add_current_requested.emit)
	header.add_child(add_button)

	item_list = ItemList.new()
	item_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	item_list.allow_reselect = true
	item_list.max_text_lines = 1
	item_list.max_columns = 1
	item_list.icon_mode = ItemList.ICON_MODE_LEFT
	item_list.fixed_icon_size = Vector2i.ONE * int(ICON_SIZE * _ui_scale)
	add_child(item_list)
	item_list.item_selected.connect(_on_item_selected)
	item_list.item_clicked.connect(_on_item_clicked)
	item_list.draw.connect(_on_item_list_draw)
	item_list.mouse_exited.connect(_clear_drop_hover)
	item_list.set_drag_forwarding(_get_list_drag_data, _can_drop_list_data, _drop_list_data)

	empty_label = Label.new()
	empty_label.text = "No places yet.\nClick + or drag folders here."
	empty_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	empty_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	empty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	empty_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	empty_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	empty_label.modulate = Color(1, 1, 1, 0.6)
	item_list.add_child(empty_label)

	_context_menu = PopupMenu.new()
	add_child(_context_menu)
	_context_menu.id_pressed.connect(_on_context_menu_id)

	_rebuild()

func _notification(what:int) -> void:
	if what == NOTIFICATION_DRAG_END:
		_clear_drop_hover()


#region Places API

func has_path(path:String) -> bool:
	var norm = normalize_dir(path)
	if norm.is_empty():
		return false
	for entry in _entries:
		if entry.path == norm:
			return true
	return false

## Adds one folder bookmark; returns false if empty or already present.
func add_place(path:String, label:String = "") -> bool:
	var norm = normalize_dir(path)
	if norm.is_empty() or has_path(norm):
		return false
	var display = label.strip_edges()
	if display.is_empty():
		display = _default_label(norm)
	_entries.append({"name": display, "path": norm})
	_rebuild()
	places_changed.emit()
	return true

## Adds every folder path (ending with "/") not already bookmarked; returns how many were new.
func add_places(paths:PackedStringArray) -> int:
	var added = 0
	for path in paths:
		if not path.ends_with("/"):
			continue
		var norm = normalize_dir(path)
		if norm.is_empty() or has_path(norm):
			continue
		_entries.append({"name": _default_label(norm), "path": norm})
		added += 1
	if added > 0:
		_rebuild()
		places_changed.emit()
	return added

func remove_at(index:int) -> void:
	if index < 0 or index >= _entries.size():
		return
	_entries.remove_at(index)
	_rebuild()
	places_changed.emit()

func remove_place(path:String) -> bool:
	var norm = normalize_dir(path)
	for i in _entries.size():
		if _entries[i].path == norm:
			remove_at(i)
			return true
	return false

func rename_at(index:int, new_name:String) -> bool:
	if index < 0 or index >= _entries.size():
		return false
	var trimmed = new_name.strip_edges()
	if trimmed.is_empty() or trimmed == _entries[index].name:
		return false
	_entries[index].name = trimmed
	_rebuild()
	places_changed.emit()
	return true

func move_item(from:int, to:int) -> void:
	if from < 0 or from >= _entries.size() or to < 0 or to >= _entries.size() or from == to:
		return
	var entry = _entries.pop_at(from)
	_entries.insert(to, entry)
	_rebuild()
	places_changed.emit()

func get_places() -> Array:
	var out:Array = []
	for entry in _entries:
		out.append({"name": entry.name, "path": entry.path})
	return out

func set_places(entries:Array) -> void:
	_entries.clear()
	for entry in entries:
		if not (entry is Dictionary):
			continue
		var norm = normalize_dir(str(entry.get("path", "")))
		if norm.is_empty() or has_path(norm):
			continue
		var label = str(entry.get("name", "")).strip_edges()
		if label.is_empty():
			label = _default_label(norm)
		_entries.append({"name": label, "path": norm})
	_rebuild()

## Updates the "+" button state for the browser's current folder.
func set_current_dir(dir:String) -> void:
	_current_dir = normalize_dir(dir)
	_update_add_button()

func refresh_existence() -> void:
	_rebuild()

## Home plus Desktop and Downloads when they exist on disk.
static func default_places() -> Array:
	var home = _home_dir()
	if home.is_empty():
		return []
	var places:Array = [{"name": "Home", "path": normalize_dir(home)}]
	for sub in ["Desktop", "Downloads"]:
		var dir = normalize_dir(home.path_join(sub))
		if DirAccess.dir_exists_absolute(dir):
			places.append({"name": sub, "path": dir})
	return places

static func normalize_dir(path:String) -> String:
	path = path.strip_edges().replace("\\", "/")
	if path.is_empty():
		return ""
	if path == "~" or path.begins_with("~/"):
		var home = _home_dir()
		if not home.is_empty():
			path = home.path_join(path.trim_prefix("~").trim_prefix("/")) if path != "~" else home
	return path if path.ends_with("/") else path + "/"

static func _home_dir() -> String:
	var home = OS.get_environment("HOME")
	if home.is_empty():
		home = OS.get_environment("USERPROFILE").replace("\\", "/")
	return home

static func _default_label(dir:String) -> String:
	if FileList.is_root_dir(dir):
		return dir
	var label = dir.trim_suffix("/").get_file()
	return label if not label.is_empty() else dir

#endregion


func _rebuild() -> void:
	if not is_node_ready():
		return
	item_list.clear()
	var folder_icon = Icons.get_icon(&"Folder")
	var broken_icon = Icons.get_icon(&"FileBroken")
	for entry in _entries:
		var exists = DirAccess.dir_exists_absolute(entry.path)
		var idx = item_list.add_item(entry.name, folder_icon if exists else broken_icon)
		item_list.set_item_metadata(idx, entry.path)
		item_list.set_item_tooltip(idx, entry.path if exists else "%s (missing)" % entry.path)
		if exists:
			item_list.set_item_icon_modulate(idx, folder_color)
		else:
			item_list.set_item_custom_fg_color(idx, Color(1, 1, 1, 0.45))
			item_list.set_item_icon_modulate(idx, Color(1, 1, 1, 0.45))
	empty_label.visible = _entries.is_empty()
	_update_add_button()
	item_list.queue_redraw()

func _update_add_button() -> void:
	if not is_instance_valid(add_button):
		return
	var can_add = not _current_dir.is_empty() and not has_path(_current_dir)
	add_button.disabled = not can_add
	add_button.tooltip_text = "Add current folder to Places" if can_add else "Current folder is already in Places"

func _on_item_selected(index:int) -> void:
	if index < 0 or index >= _entries.size():
		return
	var path:String = _entries[index].path
	item_list.deselect_all()
	place_selected.emit(path)

func _on_item_clicked(index:int, _at_position:Vector2, mouse_button_index:int) -> void:
	if mouse_button_index != MOUSE_BUTTON_RIGHT or index < 0 or index >= _entries.size():
		return
	_context_index = index
	_context_menu.clear()
	_context_menu.add_icon_item(Icons.get_icon(&"Edit"), "Rename…", MenuId.RENAME)
	_context_menu.add_icon_item(Icons.get_icon(&"Remove"), "Remove", MenuId.REMOVE)
	_context_menu.add_separator()
	_context_menu.add_icon_item(Icons.get_icon(&"Filesystem"), _reveal_label(), MenuId.REVEAL)
	_context_menu.add_icon_item(Icons.get_icon(&"ActionCopy"), "Copy Path", MenuId.COPY_PATH)
	Popups.popup_menu_at_mouse(_context_menu, self)

func _on_context_menu_id(id:int) -> void:
	var idx = _context_index
	if idx < 0 or idx >= _entries.size():
		return
	var entry = _entries[idx]
	match id:
		MenuId.RENAME:
			Popups.prompt_text(self, "Rename Place", entry.name, func(text:String): rename_at(idx, text))
		MenuId.REMOVE:
			remove_at(idx)
		MenuId.REVEAL:
			OS.shell_show_in_file_manager(entry.path, true)
		MenuId.COPY_PATH:
			DisplayServer.clipboard_set(entry.path)

func _on_item_list_draw() -> void:
	AltLineColor.draw_lines(item_list)
	if _drop_hovered:
		var accent = item_list.get_theme_color(&"accent_color", &"Editor") if item_list.has_theme_color(&"accent_color", &"Editor") else folder_color
		item_list.draw_rect(Rect2(Vector2.ZERO, item_list.size), accent, false, 2.0)

func _clear_drop_hover() -> void:
	if _drop_hovered:
		_drop_hovered = false
		if is_instance_valid(item_list):
			item_list.queue_redraw()


#region Drag and drop

func _get_list_drag_data(at_position:Vector2) -> Variant:
	var idx = item_list.get_item_at_position(at_position, true)
	if idx < 0 or idx >= _entries.size():
		return null
	var preview = Label.new()
	preview.text = _entries[idx].name
	item_list.set_drag_preview(preview)
	return {"type": DRAG_TYPE, "from": self, "index": idx}

func _can_drop_list_data(_at_position:Vector2, data:Variant) -> bool:
	if data is Dictionary and data.get("type") == DRAG_TYPE and data.get("from") == self:
		_clear_drop_hover()
		return true
	if FileList.is_drop_data(data):
		for path in data.files:
			if str(path).ends_with("/") and not has_path(str(path)):
				if not _drop_hovered:
					_drop_hovered = true
					item_list.queue_redraw()
				return true
	_clear_drop_hover()
	return false

func _drop_list_data(at_position:Vector2, data:Variant) -> void:
	_clear_drop_hover()
	if data is Dictionary and data.get("type") == DRAG_TYPE and data.get("from") == self:
		var from_idx = int(data.get("index", -1))
		var to_idx = item_list.get_item_at_position(at_position, true)
		if to_idx < 0:
			to_idx = _entries.size() - 1
		move_item(from_idx, to_idx)
		return
	if FileList.is_drop_data(data):
		add_places(PackedStringArray(data.files))

#endregion


static func _reveal_label() -> String:
	match OS.get_name():
		"macOS": return "Reveal in Finder"
		"Windows": return "Show in Explorer"
	return "Show in File Manager"
