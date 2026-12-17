#! namespace AssetBrowser class PreviewPanel
extends Control

## Preview of one file or folder with a details footer. Ported from EditorFS's
## components/preview/preview_panel.gd, for files outside any project: everything is read
## straight from disk (no import database), types come from FileKinds, icons from UIRuntime.Icons.

const UControl = preload("uid://cdo8rcof3ilt1") #! resolve UtilR.Nodes.UControl
const TextViewer = preload("uid://pkyepa1hmp4") #! resolve ResourceView.TextViewer
const SceneViewer = preload("uid://crni663ngyj7x") #! resolve ResourceView.SceneViewer
const AudioViewer = preload("uid://nr6x1hml6b41") #! resolve ResourceView.AudioViewer
const FileKinds = preload("res://addons/_lib/asset_browser/src/file_kinds.gd")
const Icons = preload("res://addons/_lib/asset_browser/src/icons/icons.gd")

const Preview = FileKinds.Preview

# Past these, selecting a file only offers a Load button. CodeEdit bogs down long before media does.
const MAX_AUTO_LOAD_BYTES = 64 * 1024 * 1024
const MAX_TEXT_BYTES = 4 * 1024 * 1024

## Activating a path inside a preview (e.g. a node tree's resource button).
signal open_requested(path:String)
## The preview asked to show [param path] in the browser.
signal navigate_requested(path:String)
## The audio preview's Autoplay or Loop toggle changed.
signal audio_settings_changed

## Models instance as soon as they are selected; off, they wait for the Instance button.
var auto_instance_models:= true
var folder_color:= Color(0.53, 0.72, 0.97)
## Audio starts playing when an audio file is previewed.
var audio_autoplay:bool:
	get: return _audio_preview.autoplay
	set(value): _audio_preview.autoplay = value
## Audio previews replay from the start when they end.
var audio_loop:bool:
	get: return _audio_preview.loop
	set(value): _audio_preview.loop = value

var active_preview_path:String

var _main_vbox:VBoxContainer
var _preview_vbox:VBoxContainer
var _details:DetailsPanel
var _file_size:int = -1
var _allow_autoplay:= true

var _text_preview:TextViewer
var _scene_preview:SceneViewer
var _texture_preview:TextureRect
var _audio_preview:AudioViewer

# Icon + note + one action: the Instance and Load prompts, and unpreviewable notes.
var _prompt:VBoxContainer
var _prompt_icon:TextureRect
var _prompt_note:Label
var _prompt_button:Button
var _prompt_action:Callable


# ResourceView's viewers read UIRuntime.Icons directly, so the bundled icons must be registered
# before they build, also when this panel is used without a Browser.
func _init() -> void:
	Icons.register()
	_audio_preview = AudioViewer.new() # here, so audio_autoplay / audio_loop work before _ready

func _ready() -> void:
	clip_contents = true

	_main_vbox = VBoxContainer.new()
	var main_vbox = _main_vbox
	add_child(main_vbox)
	main_vbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	main_vbox.minimum_size_changed.connect(update_minimum_size)

	_preview_vbox = VBoxContainer.new()
	main_vbox.add_child(_preview_vbox)
	UControl.expand(_preview_vbox)

	_details = DetailsPanel.new()
	main_vbox.add_child(_details)

	_text_preview = TextViewer.new()
	_text_preview.editable = false
	_init_viewer(_text_preview)

	_texture_preview = TextureRect.new()
	_init_viewer(_texture_preview)
	_texture_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_texture_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED

	_init_viewer(_audio_preview)
	_audio_preview.settings_changed.connect(audio_settings_changed.emit)

	_prompt = VBoxContainer.new()
	_init_viewer(_prompt)
	_prompt_icon = TextureRect.new()
	_prompt.add_child(_prompt_icon)
	UControl.expand(_prompt_icon)
	_prompt_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_prompt_note = Label.new()
	_prompt.add_child(_prompt_note)
	_prompt_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_prompt_button = Button.new()
	_prompt_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_prompt_button.focus_mode = Control.FOCUS_NONE
	_prompt_button.pressed.connect(func(): _prompt_action.call())
	_prompt.add_child(_prompt_button)

	_details.hide()


func _notification(what:int) -> void:
	# Viewers not on show are detached, so freeing the panel wouldn't free them.
	if what == NOTIFICATION_PREDELETE:
		for viewer in [_text_preview, _scene_preview, _texture_preview, _audio_preview, _prompt]:
			if is_instance_valid(viewer) and viewer.get_parent() == null:
				viewer.free()


# The column's own minimum (the viewer's plus the details footer), so a short panel (stacked
# under collections) never clips the details. Width stays free.
func _get_minimum_size() -> Vector2:
	if not is_instance_valid(_main_vbox):
		return Vector2.ZERO
	return Vector2(0, _main_vbox.get_combined_minimum_size().y)

func clear() -> void:
	active_preview_path = ""
	_remove_current_viewer()
	_details.hide()

## [param allow_autoplay] false keeps audio from starting, for re-showing rather than selecting.
func preview_file(path:String, allow_autoplay:=true) -> void:
	if path == active_preview_path:
		return
	active_preview_path = path
	_allow_autoplay = allow_autoplay
	var is_dir = path.ends_with("/")
	_file_size = -1 if is_dir else _get_file_size(path)
	_details.set_file(path, FileKinds.describe(path), _file_size)
	_details.show()
	_remove_current_viewer()
	_show_viewer(path)


func _remove_current_viewer() -> void:
	for c in _preview_vbox.get_children():
		_preview_vbox.remove_child(c)
	# Free the instanced scene and stop audio rather than keep them alive while detached.
	if is_instance_valid(_scene_preview):
		_scene_preview.clear()
	_audio_preview.clear()
	_texture_preview.texture = null

func _show_viewer(path:String, force_load:=false) -> void:
	_texture_preview.modulate = Color.WHITE # a folder tints it
	if path.ends_with("/"):
		_show_icon(&"FolderBigThumb", folder_color)
		return
	var kind = FileKinds.get_preview(path)
	if kind == Preview.NONE:
		_show_icon(&"FileBigThumb")
		return
	var limit = MAX_TEXT_BYTES if kind == Preview.TEXT else MAX_AUTO_LOAD_BYTES
	if not force_load and _file_size > limit:
		_show_prompt("Load (%s)" % String.humanize_size(_file_size), &"Load", _show_viewer.bind(path, true))
		return
	_remove_current_viewer() # the Load prompt, when called from it
	match kind:
		Preview.TEXT:
			_add_viewer(_text_preview)
			_text_preview.set_path(path)
			_text_preview.set_caret_line(0)
			_text_preview.scroll_vertical = 0
		Preview.IMAGE:
			var texture = _load_texture(path)
			if texture == null:
				_show_load_failed(path)
				return
			_add_viewer(_texture_preview)
			_texture_preview.texture = texture
			_details.set_extra("%d × %d" % [texture.get_width(), texture.get_height()])
		Preview.MODEL:
			if auto_instance_models:
				_instance_model()
			else:
				_show_prompt("Instance (Model)", &"PackedScene", _instance_model)
		Preview.AUDIO:
			_add_viewer(_audio_preview)
			_audio_preview.set_path(path, _allow_autoplay)

func _instance_model() -> void:
	_remove_current_viewer()
	_add_viewer(_get_scene_preview()) # added first: the viewers build while inside the tree
	if not _scene_preview.show_3d([active_preview_path]):
		_show_load_failed(active_preview_path)

# Built on first use: the 3D viewer's settings singleton adds a node to the root, which fails
# while the root is still setting up children (a browser built in the main scene's _ready).
func _get_scene_preview() -> SceneViewer:
	if not is_instance_valid(_scene_preview):
		_scene_preview = SceneViewer.new()
		_init_viewer(_scene_preview)
		_scene_preview.activate_path_callable = open_requested.emit
		_scene_preview.navigate_path_callable = func(path, _calling_node): navigate_requested.emit(path)
	return _scene_preview

func _load_texture(path:String) -> Texture2D:
	var image = Image.load_from_file(path)
	if image == null or image.is_empty():
		return null
	return ImageTexture.create_from_image(image)

func _show_icon(icon_name:StringName, tint:=Color.WHITE) -> void:
	_add_viewer(_texture_preview)
	_texture_preview.texture = Icons.get_icon(icon_name)
	_texture_preview.modulate = tint

func _show_load_failed(path:String) -> void:
	_remove_current_viewer()
	_show_prompt("", &"", Callable(), "Couldn't load .%s file." % path.get_extension())

func _add_viewer(control:Control) -> void:
	_preview_vbox.add_child(control)

## No action hides the button, leaving the icon and note.
func _show_prompt(text:String, icon:StringName, action:Callable, note:="") -> void:
	_prompt_icon.texture = Icons.get_icon(&"FileBigThumb")
	_prompt_note.text = note
	_prompt_note.visible = not note.is_empty()
	_prompt_action = action
	_prompt_button.visible = action.is_valid()
	_prompt_button.text = text
	_prompt_button.icon = Icons.get_icon(icon) if icon != &"" else null
	_add_viewer(_prompt)

func _init_viewer(control:Control) -> void:
	UControl.expand(control)
	# Enter the tree once so each viewer builds its children, then detach until needed.
	_preview_vbox.add_child(control)
	_preview_vbox.remove_child(control)

static func _get_file_size(path:String) -> int:
	var file = FileAccess.open(path, FileAccess.READ)
	return file.get_length() if file else -1


class DetailsPanel extends VBoxContainer:

	var title_label:= Label.new()
	var file_type_label:= Label.new()
	var size_label:= Label.new()
	var extra_label:= Label.new()
	var modified_label:= Label.new()
	var path_label:= Label.new()

	func _ready() -> void:
		add_child(HSeparator.new())
		for label in [title_label, file_type_label, size_label, extra_label, modified_label, path_label]:
			add_child(label)
			label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			label.clip_text = true
		title_label.add_theme_font_size_override(&"font_size", int(get_theme_default_font_size() * 1.15))
		path_label.modulate = Color(1, 1, 1, 0.6)
		path_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS_FORCE
		path_label.mouse_filter = Control.MOUSE_FILTER_PASS

	## file_size < 0 (folders) hides the size row.
	func set_file(path:String, file_type:String, file_size:int) -> void:
		title_label.text = path.trim_suffix("/").get_file()
		file_type_label.text = file_type
		size_label.visible = file_size >= 0
		if file_size >= 0:
			size_label.text = "Size: %s" % String.humanize_size(file_size)
		set_extra("")
		var mtime = FileAccess.get_modified_time(path.trim_suffix("/"))
		modified_label.visible = mtime > 0
		modified_label.text = "Modified: %s" % Time.get_datetime_string_from_unix_time(mtime, true)
		path_label.text = path
		path_label.tooltip_text = path

	## A viewer-specific line, e.g. image dimensions. Empty hides it.
	func set_extra(text:String) -> void:
		extra_label.text = text
		extra_label.visible = not text.is_empty()
