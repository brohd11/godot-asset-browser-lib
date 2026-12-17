#! namespace AssetBrowser class Workspace
extends HSplitContainer

## The browser with a collections panel beside it. Files go into collections by dragging them
## from the browser or with its right-click "Add to Collection"; selecting a collection's file
## previews it in the browser.

const Browser = preload("res://addons/_lib/asset_browser/src/browser.gd")
const CollectionsPanel = preload("res://addons/_lib/asset_browser/src/collections_panel.gd")
const CollectionStore = preload("res://addons/_lib/asset_browser/src/collection_store.gd")
const Icons = preload("res://addons/_lib/asset_browser/src/icons/icons.gd")

const DEFAULT_COLLECTIONS_WIDTH = 300
const NEW_COLLECTION_ID = 10000

var store:CollectionStore
var browser:Browser
var collections:CollectionsPanel

var _collections_width:= DEFAULT_COLLECTIONS_WIDTH


## [param collections_dir] defaults to CollectionStore.default_dir().
func _init(collections_dir:String = "") -> void:
	store = CollectionStore.new(collections_dir)

func _ready() -> void:
	browser = Browser.new()
	browser.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(browser)

	collections = CollectionsPanel.new(store)
	collections.size_flags_horizontal = Control.SIZE_FILL
	collections.custom_minimum_size.x = 220
	add_child(collections)

	collections.file_selected.connect(browser.preview_path)
	collections.show_in_browser_requested.connect(browser.navigate_to)
	browser.context_menu_about_to_show.connect(_add_collection_menu)
	browser.add_view_menu_toggle("Show Collections", func(): return collections.visible, set_collections_visible)
	drag_ended.connect(func(): _collections_width = int(collections.size.x))
	resized.connect(_apply_collections_width)
	_apply_collections_width.call_deferred()


func set_collections_visible(shown:bool) -> void:
	if not shown and collections.visible:
		_collections_width = int(collections.size.x)
	collections.visible = shown
	if shown:
		_apply_collections_width.call_deferred()

func get_state() -> Dictionary:
	return {
		"browser": browser.get_state(),
		"collections_visible": collections.visible,
		"collections_width": int(collections.size.x) if collections.visible else _collections_width,
		"current_collection": collections.get_current_collection(),
		"copy_destinations": collections.destinations.duplicate(),
	}

func set_state(state:Dictionary) -> void:
	browser.set_state(state.get("browser", {}))
	_collections_width = int(state.get("collections_width", DEFAULT_COLLECTIONS_WIDTH))
	var destinations = state.get("copy_destinations", {})
	if destinations is Dictionary:
		collections.destinations = destinations.duplicate()
		for collection_name in destinations:
			var view = collections.get_view(collection_name)
			if view != null:
				view.last_destination = destinations[collection_name]
	collections.set_current_collection(str(state.get("current_collection", "")))
	set_collections_visible(bool(state.get("collections_visible", true)))


# "Add to Collection ▸ <names> / New Collection…" in the browser's file menu.
func _add_collection_menu(paths:PackedStringArray, menu:PopupMenu) -> void:
	var files = Array(paths).filter(func(p:String): return not p.ends_with("/"))
	if files.is_empty():
		return
	var submenu = PopupMenu.new()
	var names = store.names()
	for i in names.size():
		submenu.add_item(names[i], i)
	if not names.is_empty():
		submenu.add_separator()
	submenu.add_icon_item(Icons.get_icon(&"Add"), "New Collection…", NEW_COLLECTION_ID)
	submenu.id_pressed.connect(func(id:int):
		set_collections_visible(true)
		if id == NEW_COLLECTION_ID:
			collections.prompt_new_collection(func(new_name): collections.add_to_collection(new_name, PackedStringArray(files)))
		elif id >= 0 and id < names.size():
			collections.add_to_collection(names[id], PackedStringArray(files)))
	submenu.content_scale_factor = get_window().content_scale_factor
	menu.add_submenu_node_item("Add to Collection", submenu)
	menu.set_item_icon(menu.item_count - 1, Icons.get_icon(&"Add"))

# The panel is the fixed child after the expanding browser, so its width is -offset.
func _apply_collections_width() -> void:
	if not collections.visible or size.x <= 0:
		return
	var width = clampi(_collections_width, int(collections.custom_minimum_size.x), int(size.x * 0.6))
	split_offset = -width
