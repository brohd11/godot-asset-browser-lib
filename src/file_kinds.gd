#! namespace AssetBrowser class FileKinds

## What a file is, judged by its extension alone. Outside the editor there is no import database
## or EditorFileSystem type to ask, and the browsed files are not part of this project, so this
## replaces FileSystemSingleton.get_file_type / FSFilter.Types for the standalone browser.

## How the preview panel shows a file.
enum Preview {
	NONE,
	TEXT,
	IMAGE,
	MODEL, ## glTF / FBX, imported at runtime by ResourceView's MeshManager
	AUDIO,
}

const FOLDER = "Folder"
const OTHER = "Other"

## Category -> icon, extensions and preview. Order is the filter menu's order.
## An extension appears in one category only.
const CATEGORIES = {
	"Image": {
		"icon": &"ImageTexture",
		"preview": Preview.IMAGE,
		"extensions": ["png", "jpg", "jpeg", "webp", "svg", "bmp", "tga", "exr", "hdr", "ktx", "dds"],
	},
	"Model": {
		"icon": &"Mesh",
		"preview": Preview.MODEL,
		"extensions": ["glb", "gltf", "fbx"],
	},
	# Recognized, but Godot has no runtime loader for these.
	"Model (no preview)": {
		"icon": &"Mesh",
		"preview": Preview.NONE,
		"extensions": ["obj", "blend", "dae", "3ds", "max", "ma", "mb", "usd", "usda", "usdz", "stl", "ply"],
		"filter_as": "Model",
	},
	"Audio": {
		"icon": &"AudioStream",
		"preview": Preview.AUDIO,
		"extensions": ["wav", "ogg", "mp3"],
	},
	"Audio (no preview)": {
		"icon": &"AudioStream",
		"preview": Preview.NONE,
		"extensions": ["flac", "aiff", "aif", "m4a", "opus"],
		"filter_as": "Audio",
	},
	# Godot text resources: their dependencies resolve against res://, which here is this app,
	# so they are shown as text rather than instanced.
	"Scene": {
		"icon": &"PackedScene",
		"preview": Preview.TEXT,
		"extensions": ["tscn", "escn"],
	},
	"Scene (binary)": {
		"icon": &"PackedScene",
		"preview": Preview.NONE,
		"extensions": ["scn"],
		"filter_as": "Scene",
	},
	"Script": {
		"icon": &"Script",
		"preview": Preview.TEXT,
		"extensions": ["gd", "cs", "gdshader", "gdshaderinc", "shader", "py", "sh", "js", "ts",
			"lua", "c", "h", "cpp", "hpp", "rs", "go", "glsl", "hlsl"],
	},
	"Text": {
		"icon": &"TextFile",
		"preview": Preview.TEXT,
		"extensions": ["txt", "md", "cfg", "ini", "log", "json", "yml", "yaml", "toml", "xml", "csv",
			"tsv", "tres", "godot", "import", "gdsh", "html", "css"],
	},
	"Font": {
		"icon": &"FontFile",
		"preview": Preview.NONE,
		"extensions": ["ttf", "otf", "woff", "woff2", "fnt"],
	},
}

static var _by_extension:Dictionary = {}


## Category of [param path]: FOLDER for "dir/" paths, OTHER when the extension is unknown.
static func get_category(path:String) -> String:
	if path.ends_with("/"):
		return FOLDER
	var category = _lookup(path)
	return category if category != "" else OTHER

## Category name used by the type filter: the "(no preview)" variants fold into their parent.
static func get_filter_category(path:String) -> String:
	var category = get_category(path)
	return CATEGORIES.get(category, {}).get("filter_as", category)

## Categories for the type filter menu, without the folded variants.
static func get_filter_categories() -> PackedStringArray:
	var out = PackedStringArray()
	for category in CATEGORIES:
		if not CATEGORIES[category].has("filter_as"):
			out.append(category)
	return out

static func get_preview(path:String) -> Preview:
	var category = _lookup(path)
	if category == "":
		return Preview.NONE
	return CATEGORIES[category].preview

static func get_icon_name(path:String) -> StringName:
	if path.ends_with("/"):
		return &"Folder"
	var category = _lookup(path)
	if category == "":
		return &"File"
	return CATEGORIES[category].icon

## Short human description, e.g. "PNG image", "GLB model", "Folder".
static func describe(path:String) -> String:
	if path.ends_with("/"):
		return FOLDER
	var ext = path.get_extension().to_upper()
	var category = get_filter_category(path)
	if category == OTHER:
		return "%s file" % ext if ext != "" else "File"
	return "%s %s" % [ext, category.to_lower()]

static func is_image(path:String) -> bool:
	return get_preview(path) == Preview.IMAGE


static func _lookup(path:String) -> String:
	if _by_extension.is_empty():
		for category in CATEGORIES:
			for ext in CATEGORIES[category].extensions:
				_by_extension[ext] = category
	return _by_extension.get(path.get_extension().to_lower(), "")
