#! namespace AssetBrowser class CollectionView
extends VBoxContainer

## One collection: its files as a list, and Copy to Folder. Files dropped from another list are
## added; Delete/Backspace or the context menu removes them.

const CollectionStore = preload("res://addons/_lib/asset_browser/src/collection_store.gd")
const FileCopier = preload("res://addons/_lib/asset_browser/src/file_copier.gd")
const FileList = preload("res://addons/_lib/asset_browser/src/file_list.gd")
const Icons = preload("res://addons/_lib/asset_browser/src/icons/icons.gd")
const Popups = preload("res://addons/_lib/asset_browser/src/util/popups.gd")

enum MenuId {OPEN, REMOVE, SHOW_IN_BROWSER, REVEAL, COPY_PATH}

signal file_selected(path:String)
signal show_in_browser_requested(path:String)
## The copy destination was chosen; hosts remember it per collection.
signal destination_chosen(collection_name:String, dir:String)

var store:CollectionStore
var collection_name:String
## Where the folder picker starts; set by the host from saved state.
var last_destination:= ""

var file_list:FileList
var copier:FileCopier
var count_label:Label
var copy_button:Button
var status_label:Label
var reveal_button:Button

var _context_menu:PopupMenu
var _context_paths:= PackedStringArray()
var _last_copy_dir:= ""


func _init(collection_store:CollectionStore, name_in_store:String) -> void:
	store = collection_store
	collection_name = name_in_store
	name = name_in_store.validate_node_name()

func _ready() -> void:
	var header = HBoxContainer.new()
	add_child(header)
	count_label = Label.new()
	count_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	count_label.clip_text = true
	header.add_child(count_label)
	copy_button = Button.new()
	copy_button.text = "Copy to Folder…"
	copy_button.icon = Icons.get_icon(&"ActionCopy")
	copy_button.focus_mode = Control.FOCUS_NONE
	copy_button.pressed.connect(choose_destination)
	header.add_child(copy_button)

	var status_row = HBoxContainer.new()
	add_child(status_row)
	status_label = Label.new()
	status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_label.clip_text = true
	status_label.modulate = Color(1, 1, 1, 0.75)
	status_row.add_child(status_label)
	reveal_button = Button.new()
	reveal_button.text = "Reveal"
	reveal_button.flat = true
	reveal_button.focus_mode = Control.FOCUS_NONE
	reveal_button.pressed.connect(func(): OS.shell_show_in_file_manager(_last_copy_dir, true))
	status_row.add_child(reveal_button)
	status_row.hide()

	file_list = FileList.new()
	file_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(file_list)
	file_list.set_display_as_list(true)
	file_list.drop_handler = add_files
	file_list.left_clicked.connect(func(path, _paths): file_selected.emit(path))
	file_list.right_clicked.connect(_on_right_clicked)
	file_list.delete_requested.connect(remove_files)

	copier = FileCopier.new()
	add_child(copier)
	copier.progress.connect(_on_copy_progress)
	copier.finished.connect(_on_copy_finished)

	_context_menu = PopupMenu.new()
	add_child(_context_menu)
	_context_menu.id_pressed.connect(_on_context_menu_id)
	refresh()


func refresh() -> void:
	var paths = store.paths(collection_name)
	file_list.set_fixed_paths(paths)
	count_label.text = "%d file%s" % [paths.size(), "" if paths.size() == 1 else "s"]
	copy_button.disabled = paths.is_empty() or copier.is_busy()

## Adds files; returns how many were new.
func add_files(paths:PackedStringArray) -> int:
	return store.add(collection_name, paths) # the store's changed signal refreshes the views

func remove_files(paths:PackedStringArray) -> void:
	store.remove(collection_name, paths)


#region Copy

## Opens the OS folder picker, then copies there.
func choose_destination() -> void:
	var dialog = FileDialog.new()
	dialog.file_mode = FileDialog.FILE_MODE_OPEN_DIR
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.use_native_dialog = true
	dialog.title = "Copy %s to…" % count_label.text
	var start = last_destination if DirAccess.dir_exists_absolute(last_destination) else OS.get_environment("HOME")
	dialog.current_dir = start
	dialog.dir_selected.connect(_on_destination_selected)
	dialog.visibility_changed.connect(func():
		if not dialog.visible:
			dialog.queue_free())
	add_child(dialog)
	dialog.content_scale_factor = get_window().content_scale_factor
	dialog.popup_centered_ratio(0.6)

func _on_destination_selected(dir:String) -> void:
	last_destination = dir
	destination_chosen.emit(collection_name, dir)
	var paths = store.paths(collection_name)
	var conflicts = FileCopier.find_conflicts(paths, dir)
	if conflicts.is_empty():
		copy_to(dir, FileCopier.Policy.SKIP)
	else:
		_ask_conflict_policy(dir, conflicts)

## Copies the whole collection into [param dir], resolving existing names with [param policy].
func copy_to(dir:String, policy:FileCopier.Policy) -> bool:
	_last_copy_dir = dir
	var started = copier.copy(store.paths(collection_name), dir, policy)
	if started:
		copy_button.disabled = true
		_show_status("Copying…", false)
	return started

func _ask_conflict_policy(dir:String, conflicts:PackedStringArray) -> void:
	var dialog = ConfirmationDialog.new()
	dialog.title = "Files already exist"
	var listed = Array(conflicts.slice(0, 8))
	if conflicts.size() > 8:
		listed.append("… and %d more" % (conflicts.size() - 8))
	dialog.dialog_text = "%d file%s already exist in %s:\n\n%s" % [
		conflicts.size(), "" if conflicts.size() == 1 else "s", dir, "\n".join(listed)]
	dialog.ok_button_text = "Keep Both"
	dialog.add_button("Overwrite", true, "overwrite")
	dialog.add_button("Skip", true, "skip")
	dialog.confirmed.connect(func(): copy_to(dir, FileCopier.Policy.KEEP_BOTH))
	dialog.custom_action.connect(func(action:StringName):
		dialog.hide()
		copy_to(dir, FileCopier.Policy.OVERWRITE if action == &"overwrite" else FileCopier.Policy.SKIP))
	dialog.visibility_changed.connect(func():
		if not dialog.visible:
			dialog.queue_free())
	add_child(dialog)
	Popups.popup_dialog(dialog, self)

func _on_copy_progress(done:int, total:int) -> void:
	_show_status("Copying %d / %d…" % [done, total], false)

func _on_copy_finished(copied:int, skipped:int, failed:PackedStringArray) -> void:
	var parts = PackedStringArray(["Copied %d" % copied])
	if skipped > 0:
		parts.append("skipped %d" % skipped)
	if not failed.is_empty():
		parts.append("failed %d" % failed.size())
	_show_status(", ".join(parts) + " → " + _last_copy_dir.trim_suffix("/").get_file(), true)
	if not failed.is_empty():
		status_label.tooltip_text = "Failed (missing or unreadable):\n" + "\n".join(failed)
	copy_button.disabled = false

func _show_status(text:String, can_reveal:bool) -> void:
	status_label.text = text
	status_label.tooltip_text = ""
	reveal_button.visible = can_reveal
	status_label.get_parent().show()

#endregion


func _on_right_clicked(_path:String, paths:PackedStringArray) -> void:
	_context_paths = paths
	_context_menu.clear()
	_context_menu.add_icon_item(Icons.get_icon(&"ExternalLink"), "Open", MenuId.OPEN)
	_context_menu.add_icon_item(Icons.get_icon(&"Remove"), "Remove from Collection", MenuId.REMOVE)
	_context_menu.add_separator()
	_context_menu.add_icon_item(Icons.get_icon(&"Folder"), "Show in Browser", MenuId.SHOW_IN_BROWSER)
	_context_menu.add_icon_item(Icons.get_icon(&"Filesystem"), "Reveal in File Manager" if OS.get_name() != "macOS" else "Reveal in Finder", MenuId.REVEAL)
	_context_menu.add_icon_item(Icons.get_icon(&"ActionCopy"), "Copy Path" if paths.size() < 2 else "Copy Paths", MenuId.COPY_PATH)
	Popups.popup_menu_at_mouse(_context_menu, self)

func _on_context_menu_id(id:int) -> void:
	if _context_paths.is_empty():
		return
	match id:
		MenuId.OPEN:
			for path in _context_paths:
				OS.shell_open(path)
		MenuId.REMOVE: remove_files(_context_paths)
		MenuId.SHOW_IN_BROWSER: show_in_browser_requested.emit(_context_paths[0])
		MenuId.REVEAL: OS.shell_show_in_file_manager(_context_paths[0], true)
		MenuId.COPY_PATH: DisplayServer.clipboard_set("\n".join(_context_paths))
