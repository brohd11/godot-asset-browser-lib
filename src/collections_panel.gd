#! namespace AssetBrowser class CollectionsPanel
extends VBoxContainer

## Every collection as a tab, a "+" for new ones. Right-click a tab to rename or delete it; drop
## files on a tab to add them to it. Keeps in step with the store's changed signal.

const TabBarContainer = preload("uid://dhohyyr2xlven") #! resolve UIRuntime.Tabs.TabBarContainer
const CollectionStore = preload("res://addons/_lib/asset_browser/src/collection_store.gd")
const CollectionView = preload("res://addons/_lib/asset_browser/src/collection_view.gd")
const FileList = preload("res://addons/_lib/asset_browser/src/file_list.gd")
const Icons = preload("res://addons/_lib/asset_browser/src/icons/icons.gd")
const Popups = preload("res://addons/_lib/asset_browser/src/util/popups.gd")

const DEFAULT_NAME = "Collection"

enum TabMenuId {RENAME, DELETE}

signal file_selected(path:String)
signal show_in_browser_requested(path:String)
signal destination_chosen(collection_name:String, dir:String)

var store:CollectionStore
var tabs:TabBarContainer
var add_button:Button
var empty_label:Label
## collection name -> last copy destination, shared with the views.
var destinations:= {}

var _tab_menu:PopupMenu
var _tab_menu_name:= ""


func _init(collection_store:CollectionStore) -> void:
	store = collection_store

func _ready() -> void:
	tabs = TabBarContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(tabs)
	add_button = Button.new()
	add_button.icon = Icons.get_icon(&"Add")
	add_button.flat = true
	add_button.focus_mode = Control.FOCUS_NONE
	add_button.tooltip_text = "New collection"
	add_button.pressed.connect(prompt_new_collection)
	tabs.get_tab_bar_hbox().add_child(add_button)
	var tab_bar:TabBar = tabs.get_tab_bar()
	tab_bar.tab_rmb_clicked.connect(_on_tab_rmb_clicked)
	tab_bar.set_drag_forwarding(Callable(), _can_drop_on_tab, _drop_on_tab)

	empty_label = Label.new()
	empty_label.text = "No collections yet.\nPress + to make one, then drag files into it."
	empty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	empty_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	empty_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	empty_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	empty_label.modulate = Color(1, 1, 1, 0.6)
	add_child(empty_label)

	_tab_menu = PopupMenu.new()
	add_child(_tab_menu)
	_tab_menu.id_pressed.connect(_on_tab_menu_id)

	store.changed.connect(sync)
	sync()


## Adds a tab for each new collection, drops tabs whose collection is gone, refreshes the rest.
func sync() -> void:
	if not is_node_ready():
		return
	var names = store.names()
	for i in range(tabs.get_tab_count() - 1, -1, -1):
		var view:CollectionView = tabs.get_tab_control(i)
		if not view.collection_name in names:
			tabs.remove_tab(i, false)
			tabs.get_tab_parent().remove_child(view)
			view.free()
	var shown = get_view_names()
	for collection_name in names:
		if not collection_name in shown:
			_add_view(collection_name)
	for i in tabs.get_tab_count():
		var view:CollectionView = tabs.get_tab_control(i)
		tabs.get_tab_bar().set_tab_title(i, view.collection_name)
		view.refresh()
	var empty = tabs.get_tab_count() == 0
	empty_label.visible = empty
	# Empty: the tab bar (with "+") stays, and the hint takes the space below it.
	tabs.size_flags_vertical = Control.SIZE_FILL if empty else Control.SIZE_EXPAND_FILL

func get_view_names() -> PackedStringArray:
	var out = PackedStringArray()
	for i in tabs.get_tab_count():
		out.append(tabs.get_tab_control(i).collection_name)
	return out

func get_current_collection() -> String:
	if tabs.get_tab_count() == 0:
		return ""
	return tabs.get_current_tab_control().collection_name

func set_current_collection(collection_name:String) -> void:
	var index = get_view_names().find(collection_name)
	if index >= 0:
		tabs.set_current_tab(index)

func get_view(collection_name:String) -> CollectionView:
	var index = get_view_names().find(collection_name)
	return tabs.get_tab_control(index) if index >= 0 else null

## Adds [param paths] to [param collection_name] and shows that tab. Returns how many were new.
func add_to_collection(collection_name:String, paths:PackedStringArray) -> int:
	var added = store.add(collection_name, paths)
	set_current_collection(collection_name)
	return added

## Asks for a name; [param then] (name) runs after the collection exists.
func prompt_new_collection(then:Callable = Callable()) -> void:
	Popups.prompt_text(self, "New Collection", _next_free_name(), func(text:String):
		if store.create(text):
			set_current_collection(text)
			if then.is_valid():
				then.call(text))


func _add_view(collection_name:String) -> void:
	var view = CollectionView.new(store, collection_name)
	view.last_destination = destinations.get(collection_name, "")
	view.file_selected.connect(file_selected.emit)
	view.show_in_browser_requested.connect(show_in_browser_requested.emit)
	view.destination_chosen.connect(func(view_name, dir):
		destinations[view_name] = dir
		destination_chosen.emit(view_name, dir))
	tabs.add_tab(view)
	tabs.get_tab_bar().set_tab_title(tabs.get_tab_count() - 1, collection_name)

func _next_free_name() -> String:
	if store.is_name_available(DEFAULT_NAME):
		return DEFAULT_NAME
	var n = 2
	while not store.is_name_available("%s %d" % [DEFAULT_NAME, n]):
		n += 1
	return "%s %d" % [DEFAULT_NAME, n]


func _on_tab_rmb_clicked(tab:int) -> void:
	_tab_menu_name = tabs.get_tab_control(tab).collection_name
	_tab_menu.clear()
	_tab_menu.add_icon_item(Icons.get_icon(&"Edit"), "Rename…", TabMenuId.RENAME)
	_tab_menu.add_icon_item(Icons.get_icon(&"Remove"), "Delete…", TabMenuId.DELETE)
	Popups.popup_menu_at_mouse(_tab_menu, self)

func _on_tab_menu_id(id:int) -> void:
	var old_name = _tab_menu_name
	match id:
		TabMenuId.RENAME:
			Popups.prompt_text(self, "Rename Collection", old_name, func(text:String): _rename(old_name, text))
		TabMenuId.DELETE:
			store.erase(old_name) # asks first

func _rename(old_name:String, new_name:String) -> void:
	var view = get_view(old_name)
	if view == null or not store.is_name_available(new_name):
		return
	# Renamed before the store reports the change, so sync() keeps this tab instead of replacing it.
	view.collection_name = new_name
	if not store.rename(old_name, new_name):
		view.collection_name = old_name
	if destinations.has(old_name):
		destinations[new_name] = destinations[old_name]
		destinations.erase(old_name)
	sync()

func _can_drop_on_tab(at_position:Vector2, data:Variant) -> bool:
	return FileList.is_drop_data(data) and tabs.get_tab_bar().get_tab_idx_at_point(at_position) >= 0

func _drop_on_tab(at_position:Vector2, data:Variant) -> void:
	var tab = tabs.get_tab_bar().get_tab_idx_at_point(at_position)
	if tab >= 0:
		add_to_collection(tabs.get_tab_control(tab).collection_name, PackedStringArray(data.files))
