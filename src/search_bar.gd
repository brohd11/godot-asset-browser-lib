#! namespace AssetBrowser class SearchBar
extends HBoxContainer

## Filter text, type menu and scope toggle. Emits query_changed after typing settles
## (FILTER_DELAY, as in EditorFS's FileSystem tab); the browser runs the search.
## Text: space-separated words, each a case-insensitive subsequence of the file name.
## "e:png" or "e:png,jpg" keeps those extensions only.

const FileKinds = preload("res://addons/_lib/asset_browser/src/file_kinds.gd")
const Icons = preload("res://addons/_lib/asset_browser/src/icons/icons.gd")

const FILTER_DELAY = 0.15
const EXT_PREFIX = "e:"
const ALL_TYPES = "All types"

signal query_changed

var line_edit:LineEdit
var type_filter:OptionButton
var scope_button:Button

## Search subfolders too (true) or only the shown folder.
var recursive:= true:
	set(value):
		recursive = value
		_update_scope_button()

var _debounce:Timer
var _busy_tick:= 0


func _ready() -> void:
	scope_button = Button.new()
	add_child(scope_button)
	scope_button.theme_type_variation = &"FlatButton"
	scope_button.focus_mode = Control.FOCUS_NONE
	scope_button.pressed.connect(func():
		recursive = not recursive
		query_changed.emit())
	_update_scope_button()

	line_edit = LineEdit.new()
	add_child(line_edit)
	line_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line_edit.placeholder_text = "Filter files (e:png for extensions)"
	line_edit.clear_button_enabled = true
	line_edit.right_icon = Icons.get_icon(&"Search")
	line_edit.text_changed.connect(func(_t): _debounce.start(FILTER_DELAY))
	line_edit.gui_input.connect(_on_line_edit_gui_input)

	type_filter = OptionButton.new()
	add_child(type_filter)
	type_filter.focus_mode = Control.FOCUS_NONE
	type_filter.add_icon_item(Icons.get_icon(&"File"), ALL_TYPES)
	for category in FileKinds.get_filter_categories():
		type_filter.add_icon_item(Icons.get_icon(FileKinds.CATEGORIES[category].icon), category)
	type_filter.item_selected.connect(func(_idx): query_changed.emit())

	_debounce = Timer.new()
	_debounce.one_shot = true
	add_child(_debounce)
	_debounce.timeout.connect(query_changed.emit)


## True when there is text or a type to filter by.
func is_active() -> bool:
	return not get_words().is_empty() or not get_extensions().is_empty() or get_category() != ""

## Filter words, without "e:" terms.
func get_words() -> PackedStringArray:
	var words = PackedStringArray()
	for word in line_edit.text.split(" ", false):
		if not word.begins_with(EXT_PREFIX):
			words.append(word)
	return words

## Lowercase extensions from "e:" terms.
func get_extensions() -> PackedStringArray:
	var exts = PackedStringArray()
	for word in line_edit.text.split(" ", false):
		if word.begins_with(EXT_PREFIX):
			for ext in word.trim_prefix(EXT_PREFIX).split(",", false):
				exts.append(ext.trim_prefix(".").to_lower())
	return exts

## Selected FileKinds filter category, or "" for all.
func get_category() -> String:
	if type_filter.selected <= 0:
		return ""
	return type_filter.get_item_text(type_filter.selected)

func clear() -> void:
	line_edit.clear()
	type_filter.select(0)
	_debounce.stop()

func focus() -> void:
	line_edit.grab_focus()
	line_edit.select_all()

## Animates the search icon while a recursive listing runs.
func set_busy(busy:bool) -> void:
	if not busy:
		line_edit.right_icon = Icons.get_icon(&"Search")
		line_edit.clear_button_enabled = true
		return
	_busy_tick = (_busy_tick + 1) % 8
	line_edit.clear_button_enabled = false
	line_edit.right_icon = Icons.get_icon(StringName("Progress%d" % (_busy_tick + 1)))


func _update_scope_button() -> void:
	if not is_instance_valid(scope_button):
		return
	scope_button.icon = Icons.get_icon(&"Filesystem" if recursive else &"Folder")
	scope_button.tooltip_text = "Searching subfolders." if recursive else "Searching this folder only."

func _on_line_edit_gui_input(event:InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		clear()
		query_changed.emit()
		line_edit.release_focus()
		line_edit.accept_event()
