#! namespace AssetBrowser class Icons

## Editor icons (Godot, MIT: svg/GODOT_LICENSE.txt) bundled for running outside the editor.
## register() hands them to UIRuntime.Icons, which prefers the live editor theme when there is
## one, so the same names work in both places.

const UIRuntimeIcons = preload("uid://c85bmi3arnaty") #! resolve UIRuntime.Icons

const ICONS = {
	&"ActionCopy": preload("res://addons/_lib/asset_browser/src/icons/svg/ActionCopy.svg"),
	&"Add": preload("res://addons/_lib/asset_browser/src/icons/svg/Add.svg"),
	&"AnimationPlayer": preload("res://addons/_lib/asset_browser/src/icons/svg/AnimationPlayer.svg"),
	&"AudioStream": preload("res://addons/_lib/asset_browser/src/icons/svg/AudioStream.svg"),
	&"AudioStreamPlayer": preload("res://addons/_lib/asset_browser/src/icons/svg/AudioStreamPlayer.svg"),
	&"AutoPlay": preload("res://addons/_lib/asset_browser/src/icons/svg/AutoPlay.svg"),
	&"Back": preload("res://addons/_lib/asset_browser/src/icons/svg/Back.svg"),
	&"Camera": preload("res://addons/_lib/asset_browser/src/icons/svg/Camera.svg"),
	&"Camera3D": preload("res://addons/_lib/asset_browser/src/icons/svg/Camera3D.svg"),
	&"Clear": preload("res://addons/_lib/asset_browser/src/icons/svg/Clear.svg"),
	&"CollisionShape3D": preload("res://addons/_lib/asset_browser/src/icons/svg/CollisionShape3D.svg"),
	&"Control": preload("res://addons/_lib/asset_browser/src/icons/svg/Control.svg"),
	&"DirectionalLight3D": preload("res://addons/_lib/asset_browser/src/icons/svg/DirectionalLight3D.svg"),
	&"Edit": preload("res://addons/_lib/asset_browser/src/icons/svg/Edit.svg"),
	&"ExternalLink": preload("res://addons/_lib/asset_browser/src/icons/svg/ExternalLink.svg"),
	&"File": preload("res://addons/_lib/asset_browser/src/icons/svg/File.svg"),
	&"FileBigThumb": preload("res://addons/_lib/asset_browser/src/icons/svg/FileBigThumb.svg"),
	&"FileBroken": preload("res://addons/_lib/asset_browser/src/icons/svg/FileBroken.svg"),
	&"FileList": preload("res://addons/_lib/asset_browser/src/icons/svg/FileList.svg"),
	&"FileThumbnail": preload("res://addons/_lib/asset_browser/src/icons/svg/FileThumbnail.svg"),
	&"FileTree": preload("res://addons/_lib/asset_browser/src/icons/svg/FileTree.svg"),
	&"Filesystem": preload("res://addons/_lib/asset_browser/src/icons/svg/Filesystem.svg"),
	&"Folder": preload("res://addons/_lib/asset_browser/src/icons/svg/Folder.svg"),
	&"FolderBigThumb": preload("res://addons/_lib/asset_browser/src/icons/svg/FolderBigThumb.svg"),
	&"FontFile": preload("res://addons/_lib/asset_browser/src/icons/svg/FontFile.svg"),
	&"Forward": preload("res://addons/_lib/asset_browser/src/icons/svg/Forward.svg"),
	&"GuiVisibilityHidden": preload("res://addons/_lib/asset_browser/src/icons/svg/GuiVisibilityHidden.svg"),
	&"GuiVisibilityVisible": preload("res://addons/_lib/asset_browser/src/icons/svg/GuiVisibilityVisible.svg"),
	&"ImageTexture": preload("res://addons/_lib/asset_browser/src/icons/svg/ImageTexture.svg"),
	&"Info": preload("res://addons/_lib/asset_browser/src/icons/svg/Info.svg"),
	&"Load": preload("res://addons/_lib/asset_browser/src/icons/svg/Load.svg"),
	&"Loop": preload("res://addons/_lib/asset_browser/src/icons/svg/Loop.svg"),
	&"Mesh": preload("res://addons/_lib/asset_browser/src/icons/svg/Mesh.svg"),
	&"MeshInstance3D": preload("res://addons/_lib/asset_browser/src/icons/svg/MeshInstance3D.svg"),
	&"MoveUp": preload("res://addons/_lib/asset_browser/src/icons/svg/MoveUp.svg"),
	&"Node": preload("res://addons/_lib/asset_browser/src/icons/svg/Node.svg"),
	&"Node3D": preload("res://addons/_lib/asset_browser/src/icons/svg/Node3D.svg"),
	&"PackedScene": preload("res://addons/_lib/asset_browser/src/icons/svg/PackedScene.svg"),
	&"PageNext": preload("res://addons/_lib/asset_browser/src/icons/svg/PageNext.svg"),
	&"PagePrevious": preload("res://addons/_lib/asset_browser/src/icons/svg/PagePrevious.svg"),
	&"Panels1": preload("res://addons/_lib/asset_browser/src/icons/svg/Panels1.svg"),
	&"Panels2": preload("res://addons/_lib/asset_browser/src/icons/svg/Panels2.svg"),
	&"Play": preload("res://addons/_lib/asset_browser/src/icons/svg/Play.svg"),
	&"Progress1": preload("res://addons/_lib/asset_browser/src/icons/svg/Progress1.svg"),
	&"Progress2": preload("res://addons/_lib/asset_browser/src/icons/svg/Progress2.svg"),
	&"Progress3": preload("res://addons/_lib/asset_browser/src/icons/svg/Progress3.svg"),
	&"Progress4": preload("res://addons/_lib/asset_browser/src/icons/svg/Progress4.svg"),
	&"Progress5": preload("res://addons/_lib/asset_browser/src/icons/svg/Progress5.svg"),
	&"Progress6": preload("res://addons/_lib/asset_browser/src/icons/svg/Progress6.svg"),
	&"Progress7": preload("res://addons/_lib/asset_browser/src/icons/svg/Progress7.svg"),
	&"Progress8": preload("res://addons/_lib/asset_browser/src/icons/svg/Progress8.svg"),
	&"Reload": preload("res://addons/_lib/asset_browser/src/icons/svg/Reload.svg"),
	&"Remove": preload("res://addons/_lib/asset_browser/src/icons/svg/Remove.svg"),
	&"Script": preload("res://addons/_lib/asset_browser/src/icons/svg/Script.svg"),
	&"Search": preload("res://addons/_lib/asset_browser/src/icons/svg/Search.svg"),
	&"Skeleton3D": preload("res://addons/_lib/asset_browser/src/icons/svg/Skeleton3D.svg"),
	&"StandardMaterial3D": preload("res://addons/_lib/asset_browser/src/icons/svg/StandardMaterial3D.svg"),
	&"Stop": preload("res://addons/_lib/asset_browser/src/icons/svg/Stop.svg"),
	&"TextFile": preload("res://addons/_lib/asset_browser/src/icons/svg/TextFile.svg"),
	&"TripleBar": preload("res://addons/_lib/asset_browser/src/icons/svg/TripleBar.svg"),
}

static var _registered := false

static func register() -> void:
	if _registered:
		return
	_registered = true
	UIRuntimeIcons.register_icons(ICONS)

static func get_icon(icon_name:StringName) -> Texture2D:
	register()
	return UIRuntimeIcons.get_icon(icon_name)
