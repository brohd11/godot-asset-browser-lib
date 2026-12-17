## Popups and dialogs are their own OS windows here (subwindows aren't embedded), so they don't
## inherit the main window's UI scale: these set it before showing them.

static func popup_menu_at(menu:PopupMenu, anchor:Control, screen_position:Vector2) -> void:
	menu.content_scale_factor = anchor.get_window().content_scale_factor
	menu.reset_size()
	menu.position = Vector2i(screen_position)
	menu.popup()

static func popup_menu_at_mouse(menu:PopupMenu, anchor:Control) -> void:
	popup_menu_at(menu, anchor, anchor.get_screen_transform() * anchor.get_local_mouse_position())

static func popup_dialog(dialog:Window, anchor:Control) -> void:
	dialog.content_scale_factor = anchor.get_window().content_scale_factor
	dialog.reset_size()
	dialog.popup_centered()

## Asks for a name with a one-line dialog; [param on_accept] gets the stripped text.
static func prompt_text(anchor:Control, title:String, initial:String, on_accept:Callable) -> ConfirmationDialog:
	var dialog = ConfirmationDialog.new()
	dialog.title = title
	var line = LineEdit.new()
	line.text = initial
	line.custom_minimum_size.x = 280
	dialog.add_child(line)
	dialog.register_text_enter(line)
	dialog.confirmed.connect(func():
		var text = line.text.strip_edges()
		if not text.is_empty():
			on_accept.call(text))
	dialog.visibility_changed.connect(func():
		if not dialog.visible:
			dialog.queue_free())
	anchor.add_child(dialog)
	popup_dialog(dialog, anchor)
	line.grab_focus()
	line.select_all()
	return dialog
