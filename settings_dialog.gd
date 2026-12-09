extends Window
# AppleWin-style configuration dialog: tabbed pages (Configuration, Input, Slots,
# Advanced) shown as a popup window. Mirrors the property sheet of AppleWin 1.32.


const VIDEO_TYPES := [
	["Color (NTSC)", 4],
	["Color (Idealized)", 1],
	["Color (RGB card)", 2],
	["Color (TV)", 3],
	["Monochrome TV", 5],
	["Monochrome Amber", 6],
	["Monochrome Green", 7],
	["Monochrome White", 8],
]


const JOY0_TYPES := [
	["Disabled", 0],
	["Joystick 1", 1],
	["Keyboard (cursors)", 2],
	["Keyboard (numpad)", 3],
	["Mouse", 4],
]

const JOY1_TYPES := [
	["Joystick 2 (disabled)", 0],
	["Keyboard (cursors)", 2],
	["Keyboard (numpad)", 3],
	["Mouse", 4],
]

var app
var tabs: TabContainer

# Widgets we read back on OK.
var computer_option: OptionButton
var confirm_reboot_check: CheckBox
var volume_slider: HSlider
var volume_value: Label
var video_option: OptionButton
var scanlines_check: CheckBox
var vblend_check: CheckBox
var hz50_check: CheckBox
var enhance_disk_check: CheckBox
var speed_slider: HSlider
var speed_value: Label
var authentic_speed_check: CheckBox

var joystick_port_option: OptionButton
var joy0_option: OptionButton
var joy1_option: OptionButton
var xtrim_spin: SpinBox
var ytrim_spin: SpinBox
var autofire_check: CheckBox
var centering_check: CheckBox
var cursor_check: CheckBox
var swap_buttons_check: CheckBox
var shift_key_check: CheckBox
var hook_system_keys_check: CheckBox
var hook_alt_enter_check: CheckBox
var gamepad_check: CheckBox
var map_tiles: Dictionary = {}
var pad_status: Label
var pad_probe: Label
var listening_target := ""
var listen_state: Dictionary = {}
var discovered_buttons := {}
var last_input := ""
var stick_armed := false

var slot_options: Dictionary = {}
var drive_sounds_check: CheckBox

var saved := {}

func setup(app_node) -> void:
	app = app_node
	title = "AppleWin Configuration"
	size = Vector2i(640, 700)
	transient = true
	exclusive = false
	close_requested.connect(_on_cancel)
	theme = _dialog_theme()
	_build()

func open(tab_index: int = 0) -> void:
	_reload_from_app()
	if tabs.get_tab_count() > 0:
		tabs.current_tab = clampi(tab_index, 0, tabs.get_tab_count() - 1)
	popup_centered(size)

# ---------------------------------------------------------------- building

func _build() -> void:
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.offset_left = 10
	root.offset_top = 10
	root.offset_right = -10
	root.offset_bottom = -10
	root.add_theme_constant_override("separation", 8)
	add_child(root)

	tabs = TabContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(tabs)

	_build_configuration_tab()
	_build_input_tab()
	_build_slots_tab()
	_build_advanced_tab()

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_END
	buttons.add_theme_constant_override("separation", 8)
	root.add_child(buttons)
	var cancel := Button.new()
	cancel.text = "Cancel"
	cancel.pressed.connect(_on_cancel)
	buttons.add_child(cancel)
	var ok := Button.new()
	ok.text = "OK"
	ok.pressed.connect(_on_ok)
	buttons.add_child(ok)

func _page(named: String) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.name = named
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = false
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tabs.add_child(scroll)
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_left", 4)
	margin.add_theme_constant_override("margin_right", 4)
	scroll.add_child(margin)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 8)
	margin.add_child(box)
	return box

func _dialog_theme() -> Theme:
	var th := Theme.new()
	var border := StyleBoxFlat.new()
	border.bg_color = Color(0.84, 0.84, 0.82)
	border.border_width_left = 1
	border.border_width_top = 1
	border.border_width_right = 1
	border.border_width_bottom = 1
	border.border_color = Color(0.35, 0.35, 0.35)
	border.corner_radius_top_left = 6
	border.corner_radius_top_right = 6
	border.corner_radius_bottom_left = 6
	border.corner_radius_bottom_right = 6
	border.content_margin_left = 8
	border.content_margin_right = 8
	border.content_margin_top = 8
	border.content_margin_bottom = 8
	th.set_stylebox("embedded_border", "Window", border)
	th.set_stylebox("embedded_unfocused_border", "Window", border)

	var page := StyleBoxFlat.new()
	page.bg_color = Color(0.92, 0.92, 0.90)
	page.border_width_left = 1
	page.border_width_top = 1
	page.border_width_right = 1
	page.border_width_bottom = 1
	page.border_color = Color(0.55, 0.55, 0.55)
	page.content_margin_left = 2
	page.content_margin_right = 2
	page.content_margin_top = 2
	page.content_margin_bottom = 2
	th.set_stylebox("panel", "TabContainer", page)
	th.set_stylebox("tabbar_background", "TabContainer", StyleBoxEmpty.new())
	th.set_stylebox("panel", "ScrollContainer", page)
	th.set_stylebox("panel", "PanelContainer", page)

	var tab_sel := StyleBoxFlat.new()
	tab_sel.bg_color = Color(0.95, 0.95, 0.93)
	tab_sel.border_width_left = 1
	tab_sel.border_width_top = 1
	tab_sel.border_width_right = 1
	tab_sel.border_color = Color(0.45, 0.45, 0.45)
	tab_sel.content_margin_left = 10
	tab_sel.content_margin_right = 10
	tab_sel.content_margin_top = 4
	tab_sel.content_margin_bottom = 4
	th.set_stylebox("tab_selected", "TabContainer", tab_sel)

	var tab_unsel := tab_sel.duplicate()
	tab_unsel.bg_color = Color(0.78, 0.78, 0.76)
	th.set_stylebox("tab_unselected", "TabContainer", tab_unsel)

	th.set_color("font_color", "Label", Color(0.08, 0.08, 0.08))
	th.set_color("font_disabled_color", "OptionButton", Color(0.30, 0.30, 0.30))
	th.set_color("font_selected_color", "TabContainer", Color(0.05, 0.05, 0.05))
	th.set_color("font_unselected_color", "TabContainer", Color(0.30, 0.30, 0.30))
	return th

func _flat_check(text_value: String) -> CheckBox:
	var c := CheckBox.new()
	c.text = text_value
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		c.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	return c

func _section(box: VBoxContainer, text: String) -> void:
	var sep := HSeparator.new()
	box.add_child(sep)
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 12)
	label.add_theme_color_override("font_color", Color(0.22, 0.22, 0.22))
	box.add_child(label)

func _row(box: VBoxContainer, text: String, min_label_width: int = 150) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var label := Label.new()
	label.text = text
	label.custom_minimum_size.x = min_label_width
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(label)
	box.add_child(row)
	return row

func _build_configuration_tab() -> void:
	var box := _page("Configuration")

	_section(box, "Computer")
	var computer_row := _row(box, "Computer:")
	computer_option = OptionButton.new()
	for entry in app.MACHINE_MODELS:
		computer_option.add_item(entry[0], entry[1])
	computer_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	computer_row.add_child(computer_option)
	var model_hint := Label.new()
	model_hint.text = "Changing the machine reloads the ROM and rebuilds the emulator."
	model_hint.add_theme_font_size_override("font_size", 10)
	model_hint.add_theme_color_override("font_color", Color(0.35, 0.35, 0.35))
	model_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(model_hint)
	confirm_reboot_check = _flat_check("Confirm reboot")
	box.add_child(confirm_reboot_check)

	_section(box, "Master Volume")
	var volume_row := _row(box, "Volume:")
	volume_slider = HSlider.new()
	volume_slider.min_value = 0
	volume_slider.max_value = 100
	volume_slider.step = 1
	volume_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	volume_slider.value_changed.connect(_on_volume_changed)
	volume_row.add_child(volume_slider)
	volume_value = Label.new()
	volume_value.custom_minimum_size.x = 44
	volume_row.add_child(volume_value)

	_section(box, "Video")
	var video_row := _row(box, "Video emulation:")
	video_option = OptionButton.new()
	for entry in VIDEO_TYPES:
		video_option.add_item(entry[0], entry[1])
	video_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	video_option.item_selected.connect(_on_video_changed)
	video_row.add_child(video_option)
	scanlines_check = CheckBox.new()
	scanlines_check.text = "Half scan lines"
	scanlines_check.toggled.connect(func(_v): _apply_video_style())
	box.add_child(scanlines_check)
	vblend_check = CheckBox.new()
	vblend_check.text = "Color vertical blend (TV emulation)"
	vblend_check.toggled.connect(func(_v): _apply_video_style())
	box.add_child(vblend_check)
	hz50_check = CheckBox.new()
	hz50_check.text = "50 Hz video refresh rate"
	hz50_check.toggled.connect(_on_hz_changed)
	box.add_child(hz50_check)

	_section(box, "Emulation Speed")
	enhance_disk_check = _flat_check("Enhance disk access speed")
	box.add_child(enhance_disk_check)
	authentic_speed_check = CheckBox.new()
	authentic_speed_check.text = "Authentic speed (1.02 MHz)"
	authentic_speed_check.toggled.connect(_on_authentic_toggled)
	box.add_child(authentic_speed_check)
	var speed_row := _row(box, "CPU speed:")
	speed_slider = HSlider.new()
	speed_slider.min_value = 10
	speed_slider.max_value = 40
	speed_slider.step = 1
	speed_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	speed_slider.value = 10
	speed_slider.value_changed.connect(_on_speed_changed)
	speed_row.add_child(speed_slider)
	speed_value = Label.new()
	speed_value.custom_minimum_size.x = 70
	speed_row.add_child(speed_value)

func _build_input_tab() -> void:
	var box := _page("Input")

	_section(box, "Joystick")
	var port_row := _row(box, "Game controller port:")
	joystick_port_option = OptionButton.new()
	joystick_port_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	joystick_port_option.add_item("Joystick 1  ($C064/$C065)", 0)
	joystick_port_option.add_item("Joystick 2  ($C066/$C067)", 1)
	joystick_port_option.add_item("Both joystick ports", 2)
	port_row.add_child(joystick_port_option)
	var port_hint := Label.new()
	port_hint.text = "Which Apple II joystick port the game controller drives."
	port_hint.add_theme_font_size_override("font_size", 10)
	port_hint.add_theme_color_override("font_color", Color(0.35, 0.35, 0.35))
	port_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(port_hint)

	var joy0_row := _row(box, "Joystick 0:")
	joy0_option = OptionButton.new()
	for entry in JOY0_TYPES:
		joy0_option.add_item(entry[0], entry[1])
	joy0_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	joy0_row.add_child(joy0_option)
	var joy1_row := _row(box, "Joystick 1:")
	joy1_option = OptionButton.new()
	for entry in JOY1_TYPES:
		joy1_option.add_item(entry[0], entry[1])
	joy1_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	joy1_row.add_child(joy1_option)

	var trim_row := _row(box, "Paddle trim:")
	xtrim_spin = SpinBox.new()
	xtrim_spin.min_value = -127
	xtrim_spin.max_value = 128
	xtrim_spin.prefix = "X "
	trim_row.add_child(xtrim_spin)
	ytrim_spin = SpinBox.new()
	ytrim_spin.min_value = -127
	ytrim_spin.max_value = 128
	ytrim_spin.prefix = "Y "
	trim_row.add_child(ytrim_spin)

	autofire_check = _flat_check("Autofire")
	box.add_child(autofire_check)
	centering_check = _flat_check("Centering control")
	box.add_child(centering_check)
	cursor_check = _flat_check("Cursor control")
	box.add_child(cursor_check)
	swap_buttons_check = _flat_check("Swap buttons 0 and 1")
	box.add_child(swap_buttons_check)
	shift_key_check = _flat_check("Shift key mod")
	box.add_child(shift_key_check)

	_section(box, "Keyboard")
	hook_system_keys_check = _flat_check("Hook system keys")
	box.add_child(hook_system_keys_check)
	hook_alt_enter_check = _flat_check("Hook Alt+Enter for emulation")
	box.add_child(hook_alt_enter_check)

	_section(box, "Game Controller")
	gamepad_check = _flat_check("Enable game controller")
	gamepad_check.toggled.connect(func(_v): _refresh_mapping_tiles())
	box.add_child(gamepad_check)
	pad_status = Label.new()
	pad_status.add_theme_font_size_override("font_size", 11)
	pad_status.add_theme_color_override("font_color", Color(0.25, 0.25, 0.25))
	pad_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(pad_status)

	pad_probe = Label.new()
	pad_probe.text = "Last input: —"
	pad_probe.add_theme_font_size_override("font_size", 11)
	pad_probe.add_theme_color_override("font_color", Color(0.30, 0.30, 0.30))
	pad_probe.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(pad_probe)

	var hint := Label.new()
	hint.text = "Click a target below, then press a button or move the left stick / D-pad on the controller."
	hint.add_theme_font_size_override("font_size", 11)
	hint.add_theme_color_override("font_color", Color(0.25, 0.25, 0.25))
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(hint)

	for group in app.TARGET_GROUPS:
		_section(box, String(group["title"]))
		var group_hint := Label.new()
		group_hint.text = String(group["hint"])
		group_hint.add_theme_font_size_override("font_size", 10)
		group_hint.add_theme_color_override("font_color", Color(0.35, 0.35, 0.35))
		group_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(group_hint)

		var grid := GridContainer.new()
		grid.columns = 2
		grid.add_theme_constant_override("h_separation", 6)
		grid.add_theme_constant_override("v_separation", 4)
		box.add_child(grid)
		for entry in group["targets"]:
			var target: String = entry[0]
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 4)
			row.size_flags_horizontal = Control.SIZE_EXPAND_FILL

			var name_label := Label.new()
			name_label.text = String(entry[1])
			name_label.custom_minimum_size.x = 96
			name_label.add_theme_font_size_override("font_size", 12)
			row.add_child(name_label)

			var tile := Button.new()
			tile.text = app.binding_label(target)
			tile.custom_minimum_size = Vector2(150, 26)
			tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			tile.pressed.connect(_begin_listen.bind(target))
			row.add_child(tile)

			var clear := Button.new()
			clear.text = "x"
			clear.custom_minimum_size.x = 24
			clear.tooltip_text = "Clear this binding"
			clear.pressed.connect(_clear_target.bind(target))
			row.add_child(clear)

			grid.add_child(row)
			map_tiles[target] = tile

	var reset_row := HBoxContainer.new()
	reset_row.alignment = BoxContainer.ALIGNMENT_END
	var reset := Button.new()
	reset.text = "Reset to Defaults"
	reset.pressed.connect(_on_reset_mappings)
	reset_row.add_child(reset)
	box.add_child(reset_row)

func _build_slots_tab() -> void:
	var box := _page("Slots")

	var info := Label.new()
	info.text = "Cards installed in the Apple II slots. Apply restarts the emulator (cold boot)."
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_theme_font_size_override("font_size", 11)
	info.add_theme_color_override("font_color", Color(0.25, 0.25, 0.25))
	box.add_child(info)

	var group := PanelContainer.new()
	var group_box := VBoxContainer.new()
	group_box.add_theme_constant_override("separation", 3)
	group.add_child(group_box)
	box.add_child(group)

	var title := Label.new()
	title.text = "Slots"
	title.add_theme_font_size_override("font_size", 12)
	title.add_theme_color_override("font_color", Color(0.30, 0.30, 0.30))
	group_box.add_child(title)
	group_box.add_child(HSeparator.new())

	for slot in range(8):
		group_box.add_child(_slot_row(slot))

	group_box.add_child(HSeparator.new())
	var aux_row := _row(group_box, "Slot Aux:", 96)
	var aux_label := Label.new()
	aux_label.text = "Extended 80-Column"
	aux_label.add_theme_font_size_override("font_size", 12)
	aux_row.add_child(aux_label)

	var reset_row := HBoxContainer.new()
	box.add_child(reset_row)
	var reset := Button.new()
	reset.text = "Reset to Default"
	reset.pressed.connect(_on_reset_slots)
	reset_row.add_child(reset)

func _slot_row(slot: int) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)

	var label := Label.new()
	label.text = "Slot %d:" % slot
	label.custom_minimum_size.x = 96
	label.add_theme_font_size_override("font_size", 12)
	row.add_child(label)

	var option := OptionButton.new()
	option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	option.custom_minimum_size.x = 190
	var choices: Array = app.core.get_slot_choices(slot) if app.core and app.core.is_running() else []
	for entry in choices:
		option.add_item(String(entry[0]), int(entry[1]))
	row.add_child(option)
	slot_options[slot] = option

	var info_btn := Button.new()
	info_btn.text = "..."
	info_btn.custom_minimum_size.x = 30
	info_btn.tooltip_text = "Card options"
	info_btn.pressed.connect(_on_slot_options.bind(slot))
	row.add_child(info_btn)
	return row

func _on_slot_options(slot: int) -> void:
	var option: OptionButton = slot_options.get(slot)
	if option == null or option.item_count == 0:
		return
	var card_name := option.get_item_text(option.selected)
	var text := "Slot %d: %s\n\n" % [slot, card_name]
	match card_name:
		"Disk II":
			text += "Use Disk > Insert Disk 1/2 (Shift+F1 / Shift+F2) to mount images."
		"Mockingboard", "Phasor":
			text += "Apple II sound card (AY-3-8910 + 6522). Slot 4 is the usual position."
		"Super Serial Card":
			text += "Serial port card; the Linux port of the core has no serial backend."
		"Mouse Interface":
			text += "AppleMouse card."
		"Saturn 128K":
			text += "Memory expansion card."
		"Z-80 SoftCard":
			text += "CP/M card (Z80 CPU)."
		"Uthernet I", "Uthernet II":
			text += "Ethernet card. Networking is disabled in this build."
		"VidHD":
			text += "IIgs Super Hi-Res video card (limited support)."
		"Empty":
			text += "No card installed in this slot."
		_:
			text += "AppleWin expansion card."
	app.show_info("Slot %d Options" % slot, text)

func _on_reset_slots() -> void:
	app.slot_overrides.clear()
	app._save_settings()
	for slot in slot_options.keys():
		_log_slot(slot)
	app._log_event("slots reset to defaults")

func _log_slot(slot: int) -> void:
	var option: OptionButton = slot_options[slot]
	app._log_event("slot %d = %s" % [slot, option.get_item_text(option.selected)])

func _refresh_slots() -> void:
	if slot_options.is_empty() or app.core == null or not app.core.is_running():
		return
	for slot in slot_options.keys():
		var option: OptionButton = slot_options[slot]
		var current: int = app.core.get_slot_card(slot)
		for i in range(option.item_count):
			if option.get_item_id(i) == current:
				option.select(i)
				break

func _build_advanced_tab() -> void:
	var box := _page("Advanced")
	_section(box, "Sound")
	drive_sounds_check = _flat_check("Disk II drive sounds")
	box.add_child(drive_sounds_check)

	_section(box, "Diagnostics")
	var log_row := HBoxContainer.new()
	box.add_child(log_row)
	var open_log := Button.new()
	open_log.text = "Open Log Folder"
	open_log.pressed.connect(func(): OS.shell_open(ProjectSettings.globalize_path("user://")))
	log_row.add_child(open_log)

	var recent_row := HBoxContainer.new()
	box.add_child(recent_row)
	var clear_recent := Button.new()
	clear_recent.text = "Clear Recent Disk List"
	clear_recent.pressed.connect(func(): app._clear_recent_disks())
	recent_row.add_child(clear_recent)

	var path_label := Label.new()
	path_label.text = "Config file: %s\nLog file: user://applewin.log" % app.config_path
	path_label.add_theme_font_size_override("font_size", 11)
	path_label.add_theme_color_override("font_color", Color(0.25, 0.25, 0.25))
	box.add_child(path_label)

# ---------------------------------------------------------------- state sync

func _reload_from_app() -> void:
	computer_option.select(_find_item(computer_option, app.machine_type))
	confirm_reboot_check.button_pressed = app.confirm_reboot
	volume_slider.value = app.core.get_master_volume() if app.core and app.core.is_running() else 100
	volume_value.text = "%d %%" % int(volume_slider.value)

	video_option.select(_find_item(video_option, app.core.get_video_type() if app.core and app.core.is_running() else 4))
	scanlines_check.button_pressed = app.scanlines
	vblend_check.button_pressed = false

	var speed := int(app.speed_option.get_item_id(app.speed_option.selected)) if app.speed_option.item_count > 0 else 10
	speed_slider.value = speed
	authentic_speed_check.button_pressed = speed == 10
	_on_speed_changed(speed_slider.value)
	_on_authentic_toggled(authentic_speed_check.button_pressed)

	joystick_port_option.select(clampi(app.joystick_port, 0, 2))
	joy0_option.select(_find_item(joy0_option, 1))
	joy1_option.select(0)
	autofire_check.button_pressed = app.autofire
	centering_check.button_pressed = app.centering_control
	cursor_check.button_pressed = app.cursor_control
	swap_buttons_check.button_pressed = app.swap_buttons
	shift_key_check.button_pressed = app.shift_key_mod
	hook_system_keys_check.button_pressed = false
	hook_alt_enter_check.button_pressed = false

	gamepad_check.button_pressed = app.controller_enabled
	listening_target = ""
	discovered_buttons.clear()
	_refresh_mapping_tiles()
	_refresh_pad_status()

	_refresh_slots()
	drive_sounds_check.button_pressed = app.drive_sounds_enabled

func _find_item(option: OptionButton, id: int) -> int:
	for i in range(option.item_count):
		if option.get_item_id(i) == id:
			return i
	return 0

func _refresh_pad_status() -> void:
	if pad_status == null:
		return
	var pads := Input.get_connected_joypads()
	if pads.is_empty():
		pad_status.text = "No controller detected. Connect a gamepad and press a button."
		return
	var pad: int = pads[0]
	pad_status.text = "Controller: %s   (buttons detected: %d)" % [Input.get_joy_name(pad), discovered_buttons.size()]

func _refresh_mapping_tiles() -> void:
	for target in map_tiles.keys():
		var tile: Button = map_tiles[target]
		if target == listening_target:
			tile.text = "Press a button or move…"
		else:
			tile.text = app.binding_label(target)
	_refresh_pad_status()

func _begin_listen(target: String) -> void:
	if not gamepad_check.button_pressed:
		gamepad_check.button_pressed = true
	listening_target = target
	last_input = ""
	listen_state.clear()
	stick_armed = false
	_refresh_mapping_tiles()

func _clear_target(target: String) -> void:
	if target == listening_target:
		listening_target = ""
	app.clear_binding(target)
	_refresh_mapping_tiles()

# Joypad events are the reliable source: they fire for every button the pad
# reports, independent of our name table.
func _input(event: InputEvent) -> void:
	handle_pad_event(event)

func handle_pad_event(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventJoypadButton:
		var b := event as InputEventJoypadButton
		if b.button_index >= 0:
			discovered_buttons[b.button_index] = true
		if b.pressed:
			_note_input("btn:%d" % b.button_index)
			_assign_from_listen("btn:%d" % b.button_index)
	elif event is InputEventJoypadMotion:
		var m := event as InputEventJoypadMotion
		if absf(m.axis_value) < 0.55:
			return
		var source := ""
		match m.axis:
			JOY_AXIS_LEFT_X:
				source = "stick:right" if m.axis_value > 0.0 else "stick:left"
			JOY_AXIS_LEFT_Y:
				source = "stick:down" if m.axis_value > 0.0 else "stick:up"
		if source != "":
			if not stick_armed:
				stick_armed = true
				return
			_note_input(source)
			_assign_from_listen(source)

func _note_input(source: String) -> void:
	last_input = app.source_label(source)
	if pad_probe != null:
		pad_probe.text = "Last input: " + last_input

func _assign_from_listen(source: String) -> void:
	if listening_target == "":
		return
	var target := listening_target
	listening_target = ""
	app.assign_binding(target, source)
	_refresh_mapping_tiles()

func _process(_delta: float) -> void:
	if not visible:
		return
	if Input.get_connected_joypads().is_empty():
		if pad_status != null:
			pad_status.text = "No controller detected. Connect a gamepad and press a button."
		return
	# Fall back to polling for pads that do not generate button events.
	if listening_target != "":
		var pad: int = Input.get_connected_joypads()[0]
		var ax := Input.get_joy_axis(pad, JOY_AXIS_LEFT_X)
		var ay := Input.get_joy_axis(pad, JOY_AXIS_LEFT_Y)
		var polled := _poll_pad_source(pad, ax, ay)
		if polled != "":
			_note_input(polled)
			_assign_from_listen(polled)

func _poll_pad_source(pad: int, ax: float, ay: float) -> String:
	for i in range(app.PAD_SCAN_BUTTONS):
		var key: String = "btn:%d" % i
		var down := Input.is_joy_button_pressed(pad, i)
		var was: bool = listen_state.get(key, false)
		listen_state[key] = down
		if down and not was:
			return key
	for axis_entry in [["stick:left", -ax], ["stick:right", ax], ["stick:up", -ay], ["stick:down", ay]]:
		var key: String = axis_entry[0]
		var active: bool = float(axis_entry[1]) > 0.6
		var was: bool = listen_state.get(key, false)
		listen_state[key] = active
		if active and not was:
			return key
	return ""

# ---------------------------------------------------------------- handlers

func _on_volume_changed(value: float) -> void:
	volume_value.text = "%d %%" % int(value)
	if app and app.core and app.core.is_running():
		app.core.set_master_volume(int(value))

func _on_video_changed(index: int) -> void:
	if app == null or app.core == null or not app.core.is_running():
		return
	var type: int = video_option.get_item_id(index)
	app.core.set_video_type(type)
	app.debug_video_type = type
	_apply_video_style()

func _apply_video_style() -> void:
	if app == null or app.core == null or not app.core.is_running():
		return
	var style := 0
	if scanlines_check.button_pressed:
		style |= 1
	if vblend_check.button_pressed:
		style |= 2
	app.core.set_video_style(style)
	app.scanlines = scanlines_check.button_pressed

func _on_hz_changed(pressed: bool) -> void:
	if app and app.core and app.core.is_running():
		app.core.set_refresh_rate(1 if pressed else 2)

func _on_authentic_toggled(pressed: bool) -> void:
	speed_slider.editable = not pressed
	if pressed:
		speed_slider.value = 10
		_on_speed_changed(10)
	else:
		_on_speed_changed(speed_slider.value)

func _on_speed_changed(value: float) -> void:
	speed_value.text = "%.2f MHz" % (value / 10.0 * 1.0205)
	if app and app.core and app.core.is_running():
		app.core.set_speed(int(value))
		if app.speed_option.item_count > 0:
			for i in range(app.speed_option.item_count):
				if app.speed_option.get_item_id(i) == int(value):
					app.speed_option.select(i)
					break

func _on_reset_mappings() -> void:
	listening_target = ""
	app._reset_button_mapping()
	_refresh_mapping_tiles()

func _on_ok() -> void:
	app.controller_enabled = gamepad_check.button_pressed
	listening_target = ""
	app.drive_sounds_enabled = drive_sounds_check.button_pressed
	app.cursor_control = cursor_check.button_pressed
	app.centering_control = centering_check.button_pressed
	app.autofire = autofire_check.button_pressed
	app.swap_buttons = swap_buttons_check.button_pressed
	app.shift_key_mod = shift_key_check.button_pressed
	app.confirm_reboot = confirm_reboot_check.button_pressed
	var new_model: int = computer_option.get_item_id(computer_option.selected)
	var model_changed: bool = new_model != app.machine_type

	# Slot assignment: only store the cards that differ from the core's current
	# configuration, so the override map stays minimal.
	var slots_changed := false
	if app.core and app.core.is_running():
		for slot in slot_options.keys():
			var option: OptionButton = slot_options[slot]
			var chosen: int = option.get_item_id(option.selected)
			if chosen != app.core.get_slot_card(int(slot)):
				app.slot_overrides[int(slot)] = chosen
				slots_changed = true
	app.joystick_port = joystick_port_option.get_item_id(joystick_port_option.selected)
	if app.core and app.core.is_running():
		app.core.set_joystick_port(app.joystick_port)
	if app.core and app.core.is_running():
		app.core.set_paddle_centering(app.centering_control)
	if app.disk_sound != null:
		app.disk_sound.set_enabled(app.drive_sounds_enabled)

	app._save_settings()

	app._set_controller_check()
	app._set_drive_sounds_check()
	app._log_event("settings applied: model=%d controller=%s drive_sounds=%s bindings=%s" % [
		new_model, str(app.controller_enabled), str(app.drive_sounds_enabled), str(app.controller_bindings)])
	app.dialog_open = false
	hide()
	if model_changed:
		app.restart_with_machine(new_model)
	elif slots_changed:
		app.restart_with_slots()

func _on_cancel() -> void:
	app.dialog_open = false
	hide()
