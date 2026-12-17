# AssetBrowser

A standalone file browser for game assets, made to run outside the editor: in an exported app or
a game. It shows a folder as a grid (with image thumbnails) or a list, has a search bar, and
previews files with [ResourceView](https://github.com/brohd11/godot-resource-view): glTF/FBX
models in 3D, images, wav/ogg/mp3 with play/seek, and text with syntax colors. Everything is read
straight from disk; the browsed files don't need to be part of a Godot project.

It takes its design from EditorFS's FileSystem tab, but has none of the editor coupling: no
FileSystemSingleton, no editor dock, no EditorInterface.

## Usage

```gdscript
var browser = AssetBrowser.Browser.new()
add_child(browser)
browser.navigate_to("~/assets") # a folder, or a file to select and preview
```

`get_state()` / `set_state()` cover the view options (grid or list, places list/visibility/width,
preview visibility and width, hidden files, search scope, audio autoplay and loop, stacked panels)
for the host to persist. Double-click or
Enter browses into folders; files open in their OS app only on request (right-click → Open,
Cmd+Down, or `open_path()`).

`AssetBrowser.Workspace` adds a collections panel beside the browser: named lists of files
gathered from any folders, copied out together with **Copy to Folder…**.

```gdscript
var workspace = AssetBrowser.Workspace.new() # collections in CollectionStore.default_dir()
add_child(workspace)
workspace.browser.navigate_to("/Volumes/NAS/Audio")
```

## Parts

- `Browser`: the toolbar (back/forward/up, breadcrumbs, typed path, and a ☰ view menu with List
  View, Show Places, Show Preview and Show Hidden Files), the search bar (with a Places sidebar
  toggle button beside the scope toggle), and the Places sidebar, file list and preview in splits.
  Keys: Ctrl/Cmd+F search, Ctrl/Cmd+L type a path, Ctrl/Cmd+Shift+. hidden files,
  Alt+Left/Right or Cmd+[ / ] history, Cmd+Up up a level, Backspace up a level from the list.
- `PlacesPanel`: single-list folder bookmarks on the left of the file list (defaults to Home,
  Desktop and Downloads when present). Click a place to navigate; add folders via the header `+`
  button, dragging from the file list, or right-clicking folders / background / breadcrumbs → Add
  to Places; drag items to reorder; right-click an item to rename, remove, reveal, or copy path.
- Side panels: the preview and anything added with `Browser.add_side_panel()` share the
  browser's split. `set_panels_stacked(true)` puts them in one column instead, the preview at the
  bottom (☰ → Stack Preview and Collections in a Workspace). Widths and the stacked preview height
  are kept in the state.
- `FileList`: an `ItemList` of one folder or of search results, grid or list.
- `PreviewPanel`: the preview and its details footer. Audio previews have Autoplay (play on
  selection) and Loop toggles, also reachable as `audio_autoplay` / `audio_loop`.
- `Workspace`: `Browser | CollectionsPanel`. Drag files from the browser onto a collection's list
  or tab, or right-click → Add to Collection. Selecting a collection's file previews it in the
  browser. The ☰ menu gets Show Collections.
- `CollectionsPanel`: a tab per collection, "+" for a new one, right-click a tab to rename or
  delete it. `CollectionView` is one tab: the files (missing ones dimmed with a broken icon),
  Delete/Backspace to remove, and Copy to Folder… (OS folder picker; asks once what to do with
  names that already exist: Keep Both / Overwrite / Skip).
- `CollectionStore`: the collections on disk, through the Collections library's `Manager`, in
  `~/Library/Application Support/Godot/asset_browser/collections/` (macOS; `OS.get_data_dir()`
  elsewhere), outside the app's `user://` so other tools can read them.
- `FileCopier`: flat copies on a worker thread with progress; same-name sources in one batch
  never overwrite each other.
- `SearchBar`: filter words (each a subsequence of the file name), `e:png,jpg` for extensions,
  a type menu, and a subfolders/this-folder toggle.
- `ThumbnailCache`: image thumbnails decoded on worker threads.
- `FileKinds`: extension → category, icon and preview kind.
- `Icons`: editor icons bundled as SVG (Godot, MIT). They're registered with `UIRuntime.Icons`,
  which uses the live editor theme instead when there is one.

## Notes

- OBJ, .blend and other formats have no runtime loader in Godot, so they get an icon only.
  The same goes for binary `.scn`. `.tscn` / `.tres` show as text: their dependencies would
  resolve against this app's `res://`.
- EXR thumbnails need the EXR loader, which only editor builds include.

Run the tests with:

```sh
godot --headless --path . --script res://addons/_lib/asset_browser/_export_ignore/test/run_headless.gd
```
