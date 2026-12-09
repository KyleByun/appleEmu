extends Control

const SCREEN_W := 560
const SCREEN_H := 384

const DRIVE_OFF := 0
const DRIVE_READ := 1
const DRIVE_WRITE := 2
const DRIVE_PROT := 3
const DRIVE_EMPTY := 4
const DRIVE_SPIN := 5

const MENU_INSERT1 := 101
const MENU_INSERT2 := 102
const MENU_EJECT1 := 103
const MENU_EJECT2 := 104
const MENU_SWAP := 105
const MENU_QUIT := 106
const MENU_SETTINGS := 107

const MENU_RECENT_CLEAR := 1200
const RECENT_MAX := 10

const MACHINE_MODELS := [
	["Apple II (original)", 0],
	["Apple II Plus", 1],
	["Apple //e (original)", 16],
	["Apple //e (enhanced)", 17],
]

const MENU_RESET := 201
const MENU_POWER := 202
const MENU_PAUSE := 203
const MENU_SPEED1 := 204
const MENU_SPEED2 := 205
const MENU_SPEED4 := 206

const MENU_CTRL_ENABLE := 601
const MENU_CTRL_DETECT := 602
const MENU_CTRL_MAP := 603
const MENU_CTRL_RESET := 604

const MENU_COLOR := 301
const MENU_MONO_GREEN := 302
const MENU_MONO_AMBER := 303
const MENU_MONO_WHITE := 304
const MENU_MONO_TV := 305
const MENU_IDEALIZED := 306
const MENU_FULLSCREEN := 307
const MENU_SCANLINES := 308

const MENU_DRIVE_SOUNDS := 501

const MENU_ABOUT := 401
const MENU_LOG_FOLDER := 402

const FILTERS := "*.dsk, *.do, *.po, *.nib, *.woz, *.2mg, *.2img, *.zip, *.gz ; Apple II disk images"
const SETTINGS_PATH := "user://applewin.cfg"
const DiskSoundScript = preload("res://disk_sound.gd")
const SettingsDialogScript = preload("res://settings_dialog.gd")
const LOG_PATH := "user://applewin.log"

var core
var screen_rect: TextureRect
var menu_bar: PanelContainer
var status_bar: PanelContainer
var drive_leds: Array[Label] = []
var drive_names: Array[Label] = []
var drive_tracks: Array[Label] = []
var status_label: Label
var caps_led: Label
var pause_button: Button
var speed_option: OptionButton
var screen_panel: PanelContainer
var audio_player: AudioStreamPlayer
var audio_playback: AudioStreamGeneratorPlayback
var audio_capture: AudioEffectCapture
var bus_peak := 0.0
var last_bus_report := 0.0

var file_dialog: FileDialog
var about_dialog: AcceptDialog
var pending_drive := 0
var dialog_open := false

func _sync_dialog_flag() -> void:
	dialog_open = _is_dialog_open()

func _is_dialog_open() -> bool:
	if file_dialog != null and file_dialog.visible:
		return true
	if settings_dialog != null and settings_dialog.visible:
		return true
	if pad_dialog != null and pad_dialog.visible:
		return true
	if about_dialog != null and about_dialog.visible:
		return true
	return false

var windowed_size := Vector2i(1152, 940)
var windowed_position := Vector2i.ZERO
var has_windowed_geometry := false
var was_maximized := false
var last_ui_update := 0.0
var uptime := 0.0

var shot_path := ""
var shot_delay := 12.0
var quit_after := -1.0
var key_events: Array = []
var shot_done := false
var audio_debug := false
var scanlines := false
var debug_video_type := -1
var boot_at := -1.0
var boot_at_done := false
var boot_on_start := false
var debug_video_style := -1
var audio_peak := 0.0
var last_audio_report := 0.0
var settings := ConfigFile.new()
var config_path := ""
var cursor_control := false
var centering_control := true
var autofire := false
var swap_buttons := false
var shift_key_mod := false
var confirm_reboot := true
var joystick_port := 0
var machine_type := 17
var slot_overrides: Dictionary = {}
var cli_model := -1
var last_disk_dir := ""
var recent_disks: Array = []
var recent_popups: Array = []
var insert_events: Array = []
var drive_sounds_enabled := true
var disk_sound = null

var controller_enabled := true
var controller_bindings: Dictionary = {}
var pad_button_state: Dictionary = {}
var pad_live_buttons: Dictionary = {}
var pad_live_axis := Vector2.ZERO
var pad_live_device := -1
var pad_pressed: Dictionary = {}
var pad_axes := Vector2.ZERO
var pad_dpad := {}
var pad_dialog: AcceptDialog
var settings_dialog

# Every mapping is "target -> pad source", where a pad source is a physical
# button index ("btn:N") or a left-stick axis ("stick:up", ...). Click a target
# row, then press a controller button / move the stick to assign it.
const PAD_BUTTON_NAMES := {
	0: "A", 1: "B", 2: "X", 3: "Y",
	4: "Back", 5: "Guide", 6: "Start",
	7: "Left Stick", 8: "Right Stick",
	9: "LB", 10: "RB",
	11: "D-Pad Up", 12: "D-Pad Down", 13: "D-Pad Left", 14: "D-Pad Right",
}

const PAD_SOURCE_LABELS := {
	"stick:up": "Left Stick Up",
	"stick:down": "Left Stick Down",
	"stick:left": "Left Stick Left",
	"stick:right": "Left Stick Right",
}

const TARGET_GROUPS := [
	{
		"title": "Joystick Movement",
		"hint": "Drives the Apple II paddles ($C064-$C067).",
		"targets": [
			["joy:up", "Up"],
			["joy:down", "Down"],
			["joy:left", "Left"],
			["joy:right", "Right"],
		],
	},
	{
		"title": "Joystick Buttons",
		"hint": "Apple II push buttons ($C061-$C063).",
		"targets": [
			["joyb:0", "Button 0"],
			["joyb:1", "Button 1"],
		],
	},
	{
		"title": "Keyboard",
		"hint": "Keys sent to the Apple II keyboard.",
		"targets": [
			["key:Space", "Space"],
			["key:Return", "Return"],
			["key:Escape", "Escape"],
			["key:Tab", "Tab"],
			["key:Y", "Y"],
			["key:N", "N"],
			["key:1", "1"],
			["key:2", "2"],
			["key:3", "3"],
			["key:4", "4"],
			["key:5", "5"],
			["key:Left", "Left Arrow"],
			["key:Right", "Right Arrow"],
			["key:Up", "Up Arrow"],
			["key:Down", "Down Arrow"],
		],
	},
]

const PAD_SCAN_BUTTONS := 21

const TARGET_DEFAULTS := {
	"joy:up": "stick:up",
	"joy:down": "stick:down",
	"joy:left": "stick:left",
	"joy:right": "stick:right",
	"joyb:0": "btn:0",
	"joyb:1": "btn:1",
	"key:Space": "btn:2",
	"key:Return": "btn:6",
	"key:Escape": "btn:4",
	"key:Tab": "btn:3",
	"key:Y": "btn:10",
	"key:N": "btn:9",
}

const DEADZONE := 0.22

func _ready() -> void:
	_parse_debug_args()
	_load_settings()
	if cli_model >= 0:
		machine_type = cli_model
	_log_event("=== app start ===")
	_log_event("last disk folder: %s" % last_disk_dir)
	_build_theme()
	_build_ui()
	_start_core()
	_start_audio()
	_start_disk_sound()
	if core != null and core.is_running():
		core.set_joystick_port(joystick_port)
	_build_settings_dialog()
	DisplayServer.window_set_title("Apple //e (Enhanced) Emulator - AppleWin Godot Port")
	get_window().min_size = Vector2i(1000, 760)
	Input.joy_connection_changed.connect(_on_joy_connection_changed)
	set_process(true)
	set_process_unhandled_key_input(true)

func _config_dir() -> String:
	if not OS.has_feature("template"):
		return ProjectSettings.globalize_path("res://")
	var exe_dir := OS.get_executable_path().get_base_dir()
	var probe := exe_dir.path_join(".write_test")
	var f := FileAccess.open(probe, FileAccess.WRITE)
	if f != null:
		f.close()
		DirAccess.remove_absolute(probe)
		return exe_dir
	# Read-only install location (e.g. /Applications without permissions).
	return ProjectSettings.globalize_path("user://")

func _load_settings() -> void:
	config_path = _config_dir().path_join("config.json")
	if not _load_json_config():
		_load_legacy_config()
	_reset_missing_mappings()
	_save_settings()
	if last_disk_dir == "" or not DirAccess.dir_exists_absolute(last_disk_dir):
		last_disk_dir = _ensure_local_file("res://dsk/Boulder Dash.dsk").get_base_dir()
	if not DirAccess.dir_exists_absolute(last_disk_dir):
		last_disk_dir = OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)

func _load_json_config() -> bool:
	if not FileAccess.file_exists(config_path):
		return false
	var text := FileAccess.get_file_as_string(config_path)
	var parsed: Variant = JSON.parse_string(text)
	if parsed == null or not (parsed is Dictionary):
		_log_event("config.json is not readable, using defaults")
		return false
	var root: Dictionary = parsed

	last_disk_dir = String(root.get("last_disk_dir", ""))
	drive_sounds_enabled = bool(root.get("drive_sounds", true))
	controller_enabled = bool(root.get("controller_enabled", true))
	cursor_control = bool(root.get("cursor_control", false))
	centering_control = bool(root.get("centering_control", true))
	autofire = bool(root.get("autofire", false))
	swap_buttons = bool(root.get("swap_buttons", false))
	shift_key_mod = bool(root.get("shift_key_mod", false))
	confirm_reboot = bool(root.get("confirm_reboot", true))
	joystick_port = int(root.get("joystick_port", 0))
	machine_type = int(root.get("machine_type", 17))
	slot_overrides.clear()
	var slots: Variant = root.get("slot_overrides", {})
	if slots is Dictionary:
		for k in slots.keys():
			slot_overrides[int(k)] = int(slots[k])
	scanlines = bool(root.get("scan_lines", false))
	var video_type := int(root.get("video_type", -1))
	debug_video_type = video_type

	recent_disks.clear()
	var recents: Variant = root.get("recent_disks", [])
	if recents is Array:
		for entry in recents:
			if entry is String and recent_disks.size() < RECENT_MAX:
				recent_disks.append(entry)

	controller_bindings.clear()
	var bindings: Variant = root.get("bindings", {})
	if bindings is Dictionary:
		for k in bindings.keys():
			controller_bindings[String(k)] = String(bindings[k])
	_reset_missing_mappings()
	return true

func _load_legacy_config() -> void:
	if settings.load(SETTINGS_PATH) != OK:
		return
	last_disk_dir = String(settings.get_value("files", "last_disk_dir", ""))
	drive_sounds_enabled = bool(settings.get_value("audio", "drive_sounds", true))
	controller_enabled = bool(settings.get_value("input", "controller_enabled", true))
	cursor_control = bool(settings.get_value("input", "cursor_control", false))
	joystick_port = int(settings.get_value("input", "joystick_port", 0))
	machine_type = int(settings.get_value("config", "machine_type", 17))
	var recents: Variant = settings.get_value("files", "recent_disks", [])
	if recents is Array:
		for entry in recents:
			if entry is String and recent_disks.size() < RECENT_MAX:
				recent_disks.append(entry)
	# The old config file used a different binding schema, so bindings start from defaults.
	_log_event("migrated settings from %s" % SETTINGS_PATH)

func _save_settings() -> void:
	if config_path == "":
		config_path = _config_dir().path_join("config.json")
	var root := {
		"last_disk_dir": last_disk_dir,
		"recent_disks": recent_disks,
		"drive_sounds": drive_sounds_enabled,
		"controller_enabled": controller_enabled,
		"cursor_control": cursor_control,
		"centering_control": centering_control,
		"autofire": autofire,
		"swap_buttons": swap_buttons,
		"shift_key_mod": shift_key_mod,
		"confirm_reboot": confirm_reboot,
		"joystick_port": joystick_port,
		"machine_type": machine_type,
		"slot_overrides": slot_overrides,
		"scan_lines": scanlines,
		"video_type": debug_video_type,
		"bindings": controller_bindings,
	}
	var f := FileAccess.open(config_path, FileAccess.WRITE)
	if f == null:
		push_warning("Cannot write %s" % config_path)
		return
	f.store_string(JSON.stringify(root, "  "))
	f.close()

func _ensure_local_file(res_path: String) -> String:
	# The native core reads ROM and disk images with std::ifstream / open(),
	# which cannot see res:// inside an exported .pck. Copy them out once.
	if res_path == "":
		return ""
	var dir := ProjectSettings.globalize_path("user://cache")
	DirAccess.make_dir_recursive_absolute(dir)
	var out_path := dir.path_join(res_path.get_file())
	if FileAccess.file_exists(out_path):
		return out_path
	var bytes := FileAccess.get_file_as_bytes(res_path)
	if bytes.is_empty():
		return ""
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	if f == null:
		return ""
	f.store_buffer(bytes)
	f.close()
	_log_event("extracted %s -> %s" % [res_path, out_path])
	return out_path

func _log_event(message: String) -> void:
	var line := "[%s] %s" % [Time.get_datetime_string_from_system(false, true), message]
	print(line)
	var f := FileAccess.open(LOG_PATH, FileAccess.READ_WRITE)
	if f == null:
		f = FileAccess.open(LOG_PATH, FileAccess.WRITE)
	if f != null:
		f.seek_end()
		f.store_line(line)
		f.close()

func _remember_disk_path(path: String) -> void:
	var abs_path := path
	if not abs_path.is_absolute_path():
		abs_path = ProjectSettings.globalize_path(path)
	if abs_path == "" or not FileAccess.file_exists(abs_path):
		return
	for i in range(recent_disks.size()):
		if String(recent_disks[i]) == abs_path:
			recent_disks.remove_at(i)
			break
	recent_disks.push_front(abs_path)
	while recent_disks.size() > RECENT_MAX:
		recent_disks.pop_back()
	_save_settings()

func _clear_recent_disks() -> void:
	recent_disks.clear()
	_save_settings()
	_log_event("recent disk list cleared")

func _refresh_recent_popup(popup: PopupMenu, drive: int) -> void:
	popup.clear()
	var disk_filter := ["dsk", "do", "po", "nib", "woz", "2mg", "2img", "zip", "gz"]
	if recent_disks.is_empty():
		popup.add_item("(no recent disks)", -1)
		popup.set_item_disabled(0, true)
		return
	var count := 0
	for path in recent_disks:
		var p := String(path)
		var ext := p.get_extension().to_lower()
		if not disk_filter.has(ext):
			continue
		popup.add_item("%d. %s" % [count + 1, p.get_file()], count)
		popup.set_item_tooltip(count, p)
		count += 1
	if count == 0:
		popup.add_item("(no recent disks)", -1)
		popup.set_item_disabled(0, true)
		return
	popup.add_separator()
	popup.add_item("Clear Recent List", MENU_RECENT_CLEAR)

func _on_recent_pressed(index: int, drive: int) -> void:
	if index < 0 or index >= recent_disks.size():
		return
	_insert_recent(drive, String(recent_disks[index]))

func _insert_recent(drive: int, path: String) -> void:
	if not FileAccess.file_exists(path):
		status_label.text = "Recent disk is missing: %s" % path
		recent_disks.erase(path)
		_save_settings()
		return
	var ok: bool = core.insert_disk(drive, path, drive == 0)
	_log_event("recent insert drive=%d file=%s result=%s action=%s" % [drive + 1, path, str(ok), core.get_last_disk_action()])
	if ok:
		status_label.text = "Inserted %s into drive %d" % [path.get_file(), drive + 1]
		_remember_disk_path(path)
		last_ui_update = -1.0
	else:
		status_label.text = "Failed to insert disk: %s" % path

func _remember_disk_dir(path: String) -> void:
	var dir := path.get_base_dir()
	if dir == "" or not DirAccess.dir_exists_absolute(dir):
		return
	if dir == last_disk_dir:
		return
	last_disk_dir = dir
	_log_event("last disk folder changed: %s" % dir)
	_save_settings()

const LEGACY_SOURCES := {
	"btn:A": "btn:0",
	"btn:B": "btn:1",
	"btn:X": "btn:2",
	"btn:Y": "btn:3",
	"btn:Back": "btn:4",
	"btn:Start": "btn:6",
	"btn:LB": "btn:9",
	"btn:RB": "btn:10",
}

func _migrate_bindings() -> void:
	for target in controller_bindings.keys():
		var src := String(controller_bindings[target])
		if LEGACY_SOURCES.has(src):
			controller_bindings[target] = String(LEGACY_SOURCES[src])

func _reset_missing_mappings() -> void:
	_migrate_bindings()
	for group in TARGET_GROUPS:
		for entry in group["targets"]:
			var target: String = entry[0]
			if not controller_bindings.has(target) or String(controller_bindings[target]) == "":
				controller_bindings[target] = TARGET_DEFAULTS.get(target, "")
	_sync_assignments()

# Two targets may not share one pad source: the newest assignment wins.
func _sync_assignments() -> void:
	var seen := {}
	var order: Array = controller_bindings.keys()
	for target in order:
		var source := String(controller_bindings[target])
		if source == "":
			continue
		if seen.has(source):
			controller_bindings[target] = ""
		else:
			seen[source] = target

func _reset_button_mapping() -> void:
	controller_bindings = TARGET_DEFAULTS.duplicate()
	_reset_missing_mappings()
	_save_controller_settings()
	_log_event("controller mapping reset to defaults")

func assign_binding(target: String, source: String) -> void:
	controller_bindings[target] = source
	_sync_assignments()
	_save_controller_settings()
	_log_event("binding %s <- %s" % [target, source])

func clear_binding(target: String) -> void:
	controller_bindings[target] = ""
	_save_controller_settings()
	_log_event("binding %s cleared" % target)

func binding_label(target: String) -> String:
	var source := String(controller_bindings.get(target, ""))
	if source == "":
		return "—"
	if PAD_SOURCE_LABELS.has(source):
		return String(PAD_SOURCE_LABELS[source])
	if source.begins_with("btn:"):
		return source_label(source)
	return source

func source_label(source: String) -> String:
	if source == "":
		return "—"
	if PAD_SOURCE_LABELS.has(source):
		return String(PAD_SOURCE_LABELS[source])
	if source.begins_with("btn:"):
		var idx := int(source.substr(4))
		return "Button " + String(PAD_BUTTON_NAMES.get(idx, str(idx)))
	return source

func _save_controller_settings() -> void:
	_save_settings()

func _action_payload(action: String) -> Dictionary:
	match action:
		"Space":
			return {"keycode": KEY_SPACE, "unicode": 32}
		"Return":
			return {"keycode": KEY_ENTER, "unicode": 13}
		"Escape":
			return {"keycode": KEY_ESCAPE, "unicode": 27}
		"Tab":
			return {"keycode": KEY_TAB, "unicode": 9}
		"Left":
			return {"keycode": KEY_LEFT, "unicode": 0}
		"Right":
			return {"keycode": KEY_RIGHT, "unicode": 0}
		"Up":
			return {"keycode": KEY_UP, "unicode": 0}
		"Down":
			return {"keycode": KEY_DOWN, "unicode": 0}
		"Y", "N", "1", "2", "3", "4", "5":
			var c := action.to_upper().unicode_at(0)
			return {"keycode": c, "unicode": c}
	return {}

func _send_action(action: String) -> void:
	if action == "None" or core == null or not core.is_running():
		return
	if action == "Joystick Button 0":
		core.set_paddle_button(0, true)
		await get_tree().create_timer(0.08).timeout
		core.set_paddle_button(0, false)
		return
	if action == "Joystick Button 1":
		core.set_paddle_button(1, true)
		await get_tree().create_timer(0.08).timeout
		core.set_paddle_button(1, false)
		return
	var payload := _action_payload(action)
	if payload.is_empty():
		return
	core.key_event(payload["keycode"], payload["unicode"], true, false, false)

func _pad_edge(pad: int, state: Dictionary, key: String, down: bool) -> bool:
	var was := bool(state.get(key, false))
	if down == was:
		return false
	state[key] = down
	return down

func _release_pad() -> void:
	core.set_joystick_axes(0.0, 0.0)
	core.set_paddle_button(0, false)
	core.set_paddle_button(1, false)

func _process_controller() -> void:
	if core == null or not core.is_running():
		return
	if _is_dialog_open():
		_release_pad()
		return
	if not controller_enabled and not cursor_control:
		_release_pad()
		return

	var pads := Input.get_connected_joypads()
	var pad_index := -1
	if not pads.is_empty():
		pad_index = pads[0]
	elif pad_live_device >= 0 or not pad_live_buttons.is_empty() or pad_live_axis != Vector2.ZERO:
		pad_index = pad_live_device
	for cached in pad_button_state.keys():
		if not pads.has(cached):
			pad_button_state.erase(cached)
	if pad_index < 0:
		var ckx := 0.0
		var cky := 0.0
		if cursor_control:
			if Input.is_physical_key_pressed(KEY_LEFT) or Input.is_key_pressed(KEY_LEFT):
				ckx -= 1.0
			if Input.is_physical_key_pressed(KEY_RIGHT) or Input.is_key_pressed(KEY_RIGHT):
				ckx += 1.0
			if Input.is_physical_key_pressed(KEY_UP) or Input.is_key_pressed(KEY_UP):
				cky -= 1.0
			if Input.is_physical_key_pressed(KEY_DOWN) or Input.is_key_pressed(KEY_DOWN):
				cky += 1.0
		core.set_joystick_axes(ckx, cky)
		return

	var pad: int = pad_index
	if not pad_button_state.has(pad):
		pad_button_state[pad] = {}
	var state: Dictionary = pad_button_state[pad]

	var sources := _read_pad_sources(pad, state)
	var axis_x := _axis_from_targets("joy:left", "joy:right", sources)
	var axis_y := _axis_from_targets("joy:up", "joy:down", sources)

	# Cursor control: the keyboard arrows act as the joystick (AppleWin's
	# "Keyboard (cursors)" mode). The Linux frontend of the core stubs that out,
	# so it is implemented here.
	if cursor_control:
		var kx := 0.0
		var ky := 0.0
		if Input.is_physical_key_pressed(KEY_LEFT) or Input.is_key_pressed(KEY_LEFT):
			kx -= 1.0
		if Input.is_physical_key_pressed(KEY_RIGHT) or Input.is_key_pressed(KEY_RIGHT):
			kx += 1.0
		if Input.is_physical_key_pressed(KEY_UP) or Input.is_key_pressed(KEY_UP):
			ky -= 1.0
		if Input.is_physical_key_pressed(KEY_DOWN) or Input.is_key_pressed(KEY_DOWN):
			ky += 1.0
		if kx != 0.0:
			axis_x = kx
		if ky != 0.0:
			axis_y = ky

	core.set_joystick_axes(axis_x, axis_y)

	# Joystick buttons follow the level (not the edge): the release must reach the
	# emulator too, otherwise the button stays latched down.
	for target in ["joyb:0", "joyb:1"]:
		var pressed: bool = _target_active(target, sources) > 0.5
		core.set_paddle_button(0 if target == "joyb:0" else 1, pressed)

	for group in TARGET_GROUPS:
		for entry in group["targets"]:
			var target: String = entry[0]
			if not target.begins_with("key:"):
				continue
			var active := _target_active(target, sources) > 0.5
			if _pad_edge(pad, state, "k_" + target, active):
				_send_action(target.substr(4))

func _read_pad_sources(pad: int, _state: Dictionary) -> Dictionary:
	var ax := Input.get_joy_axis(pad, JOY_AXIS_LEFT_X)
	var ay := Input.get_joy_axis(pad, JOY_AXIS_LEFT_Y)
	if ax == 0.0 and ay == 0.0:
		ax = pad_live_axis.x
		ay = pad_live_axis.y
	elif pad_live_axis.length() > Vector2(ax, ay).length():
		ax = pad_live_axis.x
		ay = pad_live_axis.y
	var axn := 0.0
	var ayn := 0.0
	if absf(ax) > DEADZONE:
		axn = (ax - signf(ax) * DEADZONE) / (1.0 - DEADZONE)
	if absf(ay) > DEADZONE:
		ayn = (ay - signf(ay) * DEADZONE) / (1.0 - DEADZONE)
	var sources := {
		"stick:up": maxf(0.0, -clampf(ayn, -1.0, 1.0)),
		"stick:down": maxf(0.0, clampf(ayn, -1.0, 1.0)),
		"stick:left": maxf(0.0, -clampf(axn, -1.0, 1.0)),
		"stick:right": maxf(0.0, clampf(axn, -1.0, 1.0)),
	}
	for i in range(PAD_SCAN_BUTTONS):
		var polled := Input.is_joy_button_pressed(pad, i)
		var live := bool(pad_live_buttons.get(i, false))
		sources["btn:%d" % i] = 1.0 if (polled or live) else 0.0
	return sources

func _source_value(source: String, sources: Dictionary) -> float:
	if source == "":
		return 0.0
	return float(sources.get(source, 0.0))

const DIRECTION_ALIASES := {
	"joy:up": ["stick:up", "btn:11"],
	"joy:down": ["stick:down", "btn:12"],
	"joy:left": ["stick:left", "btn:13"],
	"joy:right": ["stick:right", "btn:14"],
}

func _target_active(target: String, sources: Dictionary) -> float:
	var value := _source_value(String(controller_bindings.get(target, "")), sources)
	# The D-pad and the left stick always act together on the joystick axes, so
	# either one moves the Apple II stick regardless of which was assigned.
	if DIRECTION_ALIASES.has(target):
		for alias in DIRECTION_ALIASES[target]:
			value = maxf(value, _source_value(String(alias), sources))
	return value

func _axis_from_targets(negative: String, positive: String, sources: Dictionary) -> float:
	var n := _target_active(negative, sources)
	var p := _target_active(positive, sources)
	return clampf(p - n, -1.0, 1.0)

func _on_joy_connection_changed(device: int, connected: bool) -> void:
	var text := "unknown"
	if connected:
		text = Input.get_joy_name(device)
	_log_event("controller %d %s: %s" % [device, "connected" if connected else "disconnected", text])
	pad_button_state.erase(device)
	last_ui_update = -1.0

func _parse_debug_args() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shot="):
			shot_path = arg.substr(7)
		elif arg.begins_with("--shot-delay="):
			shot_delay = float(arg.substr(13))
		elif arg.begins_with("--quit-after="):
			quit_after = float(arg.substr(13))
		elif arg.begins_with("--insert-at="):
			var parts := arg.substr(12).split(":", true, 2)
			if parts.size() == 3:
				insert_events.append({"time": float(parts[0]), "drive": int(parts[1]), "path": parts[2], "done": false})
		elif arg.begins_with("--boot-at="):
			boot_at = float(arg.substr(10))
		elif arg == "--boot":
			boot_on_start = true
		elif arg.begins_with("--video-type="):
			debug_video_type = int(arg.substr(13))
		elif arg.begins_with("--video-style="):
			debug_video_style = int(arg.substr(14))
		elif arg.begins_with("--ui-size="):
			var wh := arg.substr(10).split("x")
			if wh.size() == 2:
				get_window().size = Vector2i(int(wh[0]), int(wh[1]))
		elif arg.begins_with("--model="):
			cli_model = int(arg.substr(8))
		elif arg == "--audio-debug":
			audio_debug = true
		elif arg.begins_with("--keys=") or arg.begins_with("--inject="):
			var inject := arg.begins_with("--inject=")
			var base := 9 if inject else 7
			for spec in arg.substr(base).split(",", false):
				var pair := spec.split(":", false)
				if pair.size() == 2:
					key_events.append({"time": float(pair[0]), "key": pair[1].to_lower(), "inject": inject})

func _build_theme() -> void:
	var th := Theme.new()
	th.default_font_size = 13

	th.set_color("font_color", "Label", Color(0.08, 0.08, 0.08))

	var btn := StyleBoxFlat.new()
	btn.bg_color = Color(0.84, 0.83, 0.80)
	btn.border_width_left = 1
	btn.border_width_top = 1
	btn.border_width_right = 1
	btn.border_width_bottom = 1
	btn.border_color = Color(0.35, 0.35, 0.35)
	btn.corner_radius_top_left = 2
	btn.corner_radius_top_right = 2
	btn.corner_radius_bottom_left = 2
	btn.corner_radius_bottom_right = 2
	btn.content_margin_left = 8
	btn.content_margin_right = 8
	btn.content_margin_top = 3
	btn.content_margin_bottom = 3

	var btn_hover := btn.duplicate()
	btn_hover.bg_color = Color(0.90, 0.89, 0.86)
	var btn_pressed := btn.duplicate()
	btn_pressed.bg_color = Color(0.70, 0.69, 0.66)
	var btn_disabled := btn.duplicate()
	btn_disabled.bg_color = Color(0.78, 0.78, 0.78)

	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		var sb: StyleBoxFlat = btn
		if state == "hover":
			sb = btn_hover
		elif state == "pressed":
			sb = btn_pressed
		elif state == "disabled":
			sb = btn_disabled
		th.set_stylebox(state, "Button", sb)

	th.set_color("font_color", "Button", Color(0.05, 0.05, 0.05))
	th.set_color("font_hover_color", "Button", Color(0.05, 0.05, 0.05))
	th.set_color("font_pressed_color", "Button", Color(0.05, 0.05, 0.05))
	th.set_color("font_focus_color", "Button", Color(0.05, 0.05, 0.05))

	var panel := StyleBoxFlat.new()
	panel.bg_color = Color(0.75, 0.75, 0.75)
	panel.border_width_left = 1
	panel.border_width_top = 1
	panel.border_width_right = 1
	panel.border_width_bottom = 1
	panel.border_color = Color(0.55, 0.55, 0.55)
	th.set_stylebox("panel", "PanelContainer", panel)
	th.set_stylebox("panel", "Panel", panel)

	var menu_panel := panel.duplicate()
	menu_panel.bg_color = Color(0.80, 0.80, 0.78)
	th.set_stylebox("panel", "MenuButton", menu_panel)
	th.set_color("font_color", "MenuButton", Color(0.05, 0.05, 0.05))
	th.set_color("font_hover_color", "MenuButton", Color(0.05, 0.05, 0.05))
	th.set_color("font_pressed_color", "MenuButton", Color(0.05, 0.05, 0.05))

	var popup := StyleBoxFlat.new()
	popup.bg_color = Color(0.90, 0.90, 0.88)
	popup.border_width_left = 1
	popup.border_width_top = 1
	popup.border_width_right = 1
	popup.border_width_bottom = 1
	popup.border_color = Color(0.35, 0.35, 0.35)
	th.set_stylebox("panel", "PopupMenu", popup)
	th.set_color("font_color", "PopupMenu", Color(0.05, 0.05, 0.05))
	th.set_color("font_hover_color", "PopupMenu", Color(1, 1, 1))
	th.set_stylebox("hover", "PopupMenu", _flat(Color(0.20, 0.35, 0.65)))

	th.set_stylebox("panel", "AcceptDialog", popup)
	th.set_stylebox("panel", "FileDialog", popup)

	theme = th

func _flat(c: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = c
	return s

func _label(text_value: String, size: int = 13, color: Color = Color(0.08, 0.08, 0.08)) -> Label:
	var l := Label.new()
	l.text = text_value
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l

func _button(text_value: String, callback: Callable, min_width: int = 0) -> Button:
	var b := Button.new()
	b.text = text_value
	b.focus_mode = Control.FOCUS_NONE
	if min_width > 0:
		b.custom_minimum_size.x = min_width
	b.pressed.connect(callback)
	return b

func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.72, 0.72, 0.72)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	var outer := MarginContainer.new()
	outer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	outer.add_theme_constant_override("margin_left", 4)
	outer.add_theme_constant_override("margin_right", 4)
	outer.add_theme_constant_override("margin_top", 4)
	outer.add_theme_constant_override("margin_bottom", 4)
	add_child(outer)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 4)
	outer.add_child(column)

	menu_bar = PanelContainer.new()
	menu_bar.custom_minimum_size.y = 30
	column.add_child(menu_bar)
	var menu_row := HBoxContainer.new()
	menu_row.add_theme_constant_override("separation", 2)
	menu_bar.add_child(menu_row)

	menu_row.add_child(_make_menu("File", [
		["Settings...", MENU_SETTINGS],
		["-", 0],
		["Quit", MENU_QUIT],
	]))
	menu_row.add_child(_make_disk_menu())
	menu_row.add_child(_make_menu("View", [
		["Color (NTSC)", MENU_COLOR],
		["Color (Idealized)", MENU_IDEALIZED],
		["-", 0],
		["Monochrome Green", MENU_MONO_GREEN],
		["Monochrome Amber", MENU_MONO_AMBER],
		["Monochrome White", MENU_MONO_WHITE],
		["Monochrome TV", MENU_MONO_TV],
		["-", 0],
		["Scan Lines (TV)", MENU_SCANLINES],
		["Full Screen (Shift+F10)", MENU_FULLSCREEN],
	]))
	menu_row.add_child(_make_menu("Sound", [
		["Drive Sounds", MENU_DRIVE_SOUNDS],
	]))
	menu_row.add_child(_make_menu("Controller", [
		["Enable Controller", MENU_CTRL_ENABLE],
		["-", 0],
		["Detect Controllers...", MENU_CTRL_DETECT],
		["Button / Movement Mapping...", MENU_CTRL_MAP],
		["Reset Button Mapping", MENU_CTRL_RESET],
	]))
	menu_row.add_child(_make_menu("Machine", [
		["Reset (F12)", MENU_RESET],
		["Power Cycle (Shift+F12)", MENU_POWER],
		["Pause / Resume", MENU_PAUSE],
		["-", 0],
		["Speed 1x", MENU_SPEED1],
		["Speed 2x", MENU_SPEED2],
		["Speed 3.9x", MENU_SPEED4],
	]))
	menu_row.add_child(_make_menu("Help", [
		["About", MENU_ABOUT],
		["Open Log Folder", MENU_LOG_FOLDER],
	]))

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	menu_row.add_child(spacer)

	screen_panel = PanelContainer.new()
	screen_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var bezel := StyleBoxFlat.new()
	bezel.bg_color = Color(0.10, 0.10, 0.10)
	bezel.border_width_left = 1
	bezel.border_width_top = 1
	bezel.border_width_right = 1
	bezel.border_width_bottom = 1
	bezel.border_color = Color(0.30, 0.30, 0.30)
	bezel.content_margin_left = 12
	bezel.content_margin_right = 12
	bezel.content_margin_top = 12
	bezel.content_margin_bottom = 12
	screen_panel.add_theme_stylebox_override("panel", bezel)
	column.add_child(screen_panel)

	var aspect := AspectRatioContainer.new()
	aspect.ratio = float(SCREEN_W) / float(SCREEN_H)
	aspect.stretch_mode = AspectRatioContainer.STRETCH_FIT
	aspect.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	aspect.size_flags_vertical = Control.SIZE_EXPAND_FILL
	screen_panel.add_child(aspect)

	screen_rect = TextureRect.new()
	screen_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	screen_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	screen_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	screen_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	aspect.add_child(screen_rect)

	status_bar = PanelContainer.new()
	status_bar.custom_minimum_size.y = 96
	column.add_child(status_bar)
	var status_box := VBoxContainer.new()
	status_box.add_theme_constant_override("separation", 2)
	status_bar.add_child(status_box)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	status_box.add_child(row)

	for i in range(2):
		var group := _make_drive_group(i)
		row.add_child(group)

	row.add_child(VSeparator.new())
	row.add_child(_button("Swap", _on_swap, 56))
	row.add_child(_button("Reset", _on_reset, 56))
	pause_button = _button("Pause", _on_pause, 62)
	row.add_child(pause_button)

	row.add_child(VSeparator.new())
	var speed_box := VBoxContainer.new()
	speed_box.add_child(_label("Speed", 11, Color(0.25, 0.25, 0.25)))
	speed_option = OptionButton.new()
	speed_option.focus_mode = Control.FOCUS_NONE
	speed_option.custom_minimum_size.x = 140
	speed_option.add_item("1x (1.02 MHz)", 10)
	speed_option.add_item("2x (2.05 MHz)", 20)
	speed_option.add_item("3.9x (4.0 MHz)", 40)
	speed_option.item_selected.connect(_on_speed_selected)
	speed_box.add_child(speed_option)
	row.add_child(speed_box)

	var grow := Control.new()
	grow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(grow)

	var caps_box := VBoxContainer.new()
	caps_box.alignment = BoxContainer.ALIGNMENT_CENTER
	caps_led = _label("●", 20, Color(0.35, 0.35, 0.35))
	caps_led.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caps_box.add_child(caps_led)
	var caps_label := _label("Caps Lock", 11, Color(0.25, 0.25, 0.25))
	caps_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caps_box.add_child(caps_label)
	row.add_child(caps_box)

	status_label = _label("", 11, Color(0.30, 0.30, 0.30))
	status_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	status_box.add_child(status_label)

	_set_scanline_check()
	_set_drive_sounds_check()
	_set_controller_check()

	file_dialog = FileDialog.new()
	file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	file_dialog.use_native_dialog = true
	file_dialog.add_filter(FILTERS)
	file_dialog.title = "Insert Disk"
	file_dialog.file_selected.connect(_on_file_selected)
	file_dialog.canceled.connect(_on_file_canceled)
	add_child(file_dialog)

	about_dialog = AcceptDialog.new()
	about_dialog.title = "About"
	about_dialog.dialog_text = "Apple //e Emulator\n\nAppleWin core 1.32.1.0 (GPLv2)\nported to Godot 4 as a GDExtension.\n\n6502/65C02 CPU, //e memory and soft switches,\nDisk II, NTSC video, speaker.\n\nROM: Apple //e Enhanced\nInsert a disk with File > Insert Disk 1.\n\nDrive sounds: IBM 5.25\" recordings (Andres del Campo, CC BY 4.0).\n\nHotkeys:\n  Shift+F10  Full screen\n  Shift+F1   Insert disk 1\n  Shift+F2   Insert disk 2\n  F12        Reset\n  Shift+F12  Power cycle\n  Shift+Insert  Paste\n\nLog: user://applewin.log"
	about_dialog.ok_button_text = "OK"
	add_child(about_dialog)

	pad_dialog = AcceptDialog.new()
	pad_dialog.title = "Controllers"
	pad_dialog.ok_button_text = "OK"
	add_child(pad_dialog)



func _set_scanline_check() -> void:
	var popup := _find_menu_popup("View")
	if popup == null:
		return
	for i in range(popup.item_count):
		if popup.get_item_id(i) == MENU_SCANLINES:
			popup.set_item_checked(i, scanlines)

func _set_controller_check() -> void:
	var popup := _find_menu_popup("Controller")
	if popup == null:
		return
	for i in range(popup.item_count):
		if popup.get_item_id(i) == MENU_CTRL_ENABLE:
			popup.set_item_checked(i, controller_enabled)

func _set_drive_sounds_check() -> void:
	var popup := _find_menu_popup("Sound")
	if popup == null:
		return
	for i in range(popup.item_count):
		if popup.get_item_id(i) == MENU_DRIVE_SOUNDS:
			popup.set_item_checked(i, drive_sounds_enabled)

func _find_menu_popup(title: String) -> PopupMenu:
	for child in menu_bar.get_child(0).get_children():
		if child is MenuButton and child.text == title:
			return child.get_popup()
	return null

func _make_menu(title: String, items: Array) -> MenuButton:
	var m := MenuButton.new()
	m.text = title
	m.focus_mode = Control.FOCUS_NONE
	m.flat = true
	var popup := m.get_popup()
	for item in items:
		if item[0] == "-":
			popup.add_separator()
		elif item[1] == MENU_SCANLINES or item[1] == MENU_DRIVE_SOUNDS or item[1] == MENU_CTRL_ENABLE:
			popup.add_check_item(item[0], item[1])
		else:
			popup.add_item(item[0], item[1])
	popup.id_pressed.connect(_on_menu)
	return m

func _make_disk_menu() -> MenuButton:
	var m := MenuButton.new()
	m.text = "Disk"
	m.focus_mode = Control.FOCUS_NONE
	m.flat = true
	var popup := m.get_popup()
	popup.add_item("Insert Disk 1... (Shift+F1)", MENU_INSERT1)
	popup.add_item("Insert Disk 2... (Shift+F2)", MENU_INSERT2)
	popup.add_separator()
	popup.add_item("Eject Disk 1", MENU_EJECT1)
	popup.add_item("Eject Disk 2", MENU_EJECT2)
	popup.add_item("Swap Drives", MENU_SWAP)
	popup.add_separator()

	recent_popups.clear()
	for drive in range(2):
		var recent := PopupMenu.new()
		recent.name = "RecentDrive%d" % (drive + 1)
		popup.add_submenu_node_item("Recent Disks (Drive %d)" % (drive + 1), recent)
		recent.id_pressed.connect(_on_recent_pressed.bind(drive))
		recent.about_to_popup.connect(_refresh_recent_popup.bind(recent, drive))
		recent_popups.append([recent, drive])

	popup.id_pressed.connect(_on_menu)
	return m

func _make_drive_group(index: int) -> Control:
	var group := HBoxContainer.new()
	group.add_theme_constant_override("separation", 6)
	group.custom_minimum_size.x = 200

	var led := _label("●", 22, Color(0.28, 0.12, 0.12))
	led.custom_minimum_size.x = 22
	drive_leds.append(led)
	group.add_child(led)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 0)
	group.add_child(box)

	var drive_button := _button("Drive %d..." % (index + 1), func(): _open_disk_dialog(index), 80)
	box.add_child(drive_button)

	var name_label := _label("No disk", 11, Color(0.25, 0.25, 0.25))
	name_label.custom_minimum_size.x = 140
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	drive_names.append(name_label)
	box.add_child(name_label)

	var track_label := _label("Track -", 10, Color(0.35, 0.35, 0.35))
	drive_tracks.append(track_label)
	box.add_child(track_label)

	return group

func _start_core() -> void:
	core = AppleWinNode.new()
	add_child(core)

	var disk_path := ""
	if boot_on_start:
		disk_path = _ensure_local_file("res://dsk/Boulder Dash.dsk")
		if not FileAccess.file_exists(disk_path):
			disk_path = ""
	var rom_path := _ensure_local_file("res://rom/APPLE2E.ROM")
	for slot in slot_overrides.keys():
		core.set_slot_card(int(slot), int(slot_overrides[slot]))
	var ok = core.initialize(rom_path, disk_path, "", disk_path != "", machine_type)
	_log_event("core init: model=%d rom=%s disk1=%s boot=%s ok=%s action=%s" % [
		machine_type, rom_path, disk_path, str(disk_path != ""), str(ok), core.get_last_disk_action()])
	if not ok:
		status_label.text = "Failed to initialize the AppleWin core."
		return

	core.set_video_style(0 if debug_video_style < 0 else debug_video_style)
	if debug_video_type >= 0:
		core.set_video_type(debug_video_type)
	screen_rect.texture = core.get_texture()
	speed_option.select(0)

func machine_name(model: int) -> String:
	for entry in MACHINE_MODELS:
		if int(entry[1]) == model:
			return String(entry[0])
	return "Unknown"

# Switching the model or the slot configuration rebuilds the emulator: the ROM
# image, memory layout and the whole card set are chosen at start-up, so the core
# has to be recreated. Mounted disks are carried over.
func restart_emulator(reason: String) -> void:
	if core == null or not core.is_running():
		return
	var full0: String = core.get_disk_path(0)
	var full1: String = core.get_disk_path(1)

	_save_settings()
	_log_event("restart: %s, D1=%s D2=%s" % [reason, full0, full1])

	if audio_player != null:
		audio_player.stop()
		audio_player.queue_free()
		audio_player = null
		audio_playback = null
	if disk_sound != null:
		disk_sound.queue_free()
		disk_sound = null
	core.shutdown()
	core.queue_free()
	core = null
	_start_core()
	if full0 != "":
		core.insert_disk(0, full0, true)
	if full1 != "":
		core.insert_disk(1, full1, false)
	_start_audio()
	_start_disk_sound()
	last_ui_update = -1.0

func restart_with_machine(model: int) -> void:
	machine_type = model
	restart_emulator("machine -> %s (%d)" % [machine_name(model), model])

func restart_with_slots() -> void:
	restart_emulator("slots -> %s" % str(slot_overrides))

func _start_audio() -> void:
	if core == null or not core.is_running():
		return
	audio_player = AudioStreamPlayer.new()
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = 44100.0
	gen.buffer_length = 0.08
	audio_player.stream = gen
	audio_player.volume_db = 0.0
	add_child(audio_player)
	audio_player.play()
	audio_playback = audio_player.get_stream_playback()
	if audio_debug:
		audio_capture = AudioEffectCapture.new()
		audio_capture.buffer_length = 0.5
		AudioServer.add_bus_effect(0, audio_capture)

func _start_disk_sound() -> void:
	if core == null or not core.is_running():
		return
	disk_sound = DiskSoundScript.new()
	add_child(disk_sound)
	disk_sound.setup(core)
	var enable := drive_sounds_enabled and not OS.get_cmdline_user_args().has("--no-drive-sounds")
	disk_sound.set_enabled(enable)
	if OS.get_cmdline_user_args().has("--drive-sound-debug"):
		disk_sound.set_debug(true)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--drive-sound-export="):
			disk_sound.export_streams(a.substr(21))
			_log_event("drive sounds exported to %s" % a.substr(21))
	_log_event("drive sounds=%s" % str(enable))
	_log_event("slots: " + core.get_slot_config().replace("\n", " | "))

func _process(delta: float) -> void:
	if core == null or not core.is_running():
		return

	uptime += delta
	core.run_frame(delta)

	if audio_playback != null:
		# Drain the emulator at real-time rate so its speaker buffer never builds
		# up latency; drop frames only if Godot's generator buffer is full.
		var want := int(delta * 44100.0) + 1
		if want > 0:
			var samples = core.get_audio_frames(want)
			if samples.size() > 0:
				if audio_debug:
					for v in samples:
						audio_peak = maxf(audio_peak, absf(v.x))
					if uptime - last_audio_report >= 1.0:
						print("audio peak: ", audio_peak, " frames: ", samples.size())
						last_audio_report = uptime
						audio_peak = 0.0
				if audio_playback.get_frames_available() >= samples.size():
					audio_playback.push_buffer(samples)
		if audio_capture != null:
			var cn := audio_capture.get_frames_available()
			if cn > 0:
				for v in audio_capture.get_buffer(cn):
					bus_peak = maxf(bus_peak, absf(v.x))
			if uptime - last_bus_report >= 1.0:
				print("bus peak: ", bus_peak)
				last_bus_report = uptime
				bus_peak = 0.0

	var tex = core.get_texture()
	if tex != null:
		screen_rect.texture = tex

	if uptime - last_ui_update >= 0.1:
		last_ui_update = uptime
		_update_status()

	_process_controller()
	_process_boot_at()
	_process_insert_events()
	_process_debug_events()

func _update_status() -> void:
	for i in range(2):
		var status: int = core.get_disk_status(i)
		var led_color := Color(0.28, 0.12, 0.12)
		match status:
			DRIVE_READ, DRIVE_SPIN:
				led_color = Color(0.95, 0.15, 0.10)
			DRIVE_WRITE:
				led_color = Color(1.0, 0.55, 0.05)
			DRIVE_PROT:
				led_color = Color(0.95, 0.80, 0.10)
		drive_leds[i].add_theme_color_override("font_color", led_color)

		var name: String = core.get_disk_name(i)
		if name == "":
			drive_names[i].text = "No disk"
			drive_tracks[i].text = "Track -"
		else:
			drive_names[i].text = name
			drive_tracks[i].text = "Track %d" % core.get_track(i)

	caps_led.add_theme_color_override("font_color", Color(0.15, 0.85, 0.25) if core.get_caps_lock() else Color(0.35, 0.35, 0.35))
	pause_button.text = "Resume" if core.is_paused() else "Pause"

	var parts: Array[String] = []
	parts.append("Slot 6: Disk II" if core.has_disk_card() else "Slot 6: empty")
	for i in range(2):
		var status: int = core.get_disk_status(i)
		var states: Array[String] = ["off", "reading", "writing", "protected", "empty", "spinning"]
		var state: String = states[clampi(status, 0, 5)]
		var name: String = core.get_disk_name(i)
		if name == "":
			name = "no disk"
		parts.append("D%d: %s [%s]" % [i + 1, name, state])
	var pad_x_axis := 0
	var pad_y_axis := 1
	if joystick_port == 1:
		pad_x_axis = 2
		pad_y_axis = 3
	var btn0 := "[A]" if core.get_paddle_button(0) else " A "
	var btn1 := "[B]" if core.get_paddle_button(1) else " B "
	parts.append("Pad: X %3d Y %3d  %s %s" % [
		core.get_paddle_value(pad_x_axis), core.get_paddle_value(pad_y_axis), btn0, btn1])
	var msg: String = core.get_last_message()
	if msg != "":
		parts.append(msg)
	status_label.text = "   ".join(parts)

func _process_boot_at() -> void:
	if boot_at < 0.0 or boot_at_done or uptime < boot_at:
		return
	boot_at_done = true
	var disk_path := _ensure_local_file("res://dsk/Boulder Dash.dsk")
	if FileAccess.file_exists(disk_path):
		_remember_disk_path(disk_path)
		var ok: bool = core.insert_disk(0, disk_path, true)
		_log_event("boot-at insert drive=1 file=%s result=%s action=%s" % [disk_path, str(ok), core.get_last_disk_action()])
		if ok:
			status_label.text = "Inserted %s into drive 1" % disk_path.get_file()
			last_ui_update = -1.0
		else:
			status_label.text = "Failed to insert disk: %s" % disk_path

func _process_insert_events() -> void:
	for ev in insert_events:
		if ev["done"] or uptime < ev["time"]:
			continue
		ev["done"] = true
		var ok: bool = core.insert_disk(ev["drive"], ev["path"], ev["drive"] == 0)
		_log_event("test insert drive=%d file=%s result=%s action=%s" % [ev["drive"] + 1, ev["path"], str(ok), core.get_last_disk_action()])
		last_ui_update = -1.0

func _process_debug_events() -> void:
	for ev in key_events:
		if not ev.has("done") and uptime >= ev["time"]:
			ev["done"] = true
			if ev["inject"]:
				_send_input_key(ev["key"])
			else:
				_send_debug_key(ev["key"])
	if shot_path != "" and not shot_done and uptime >= shot_delay:
		shot_done = true
		await get_tree().process_frame
		var img := get_viewport().get_texture().get_image()
		img.save_png(shot_path)
		print("screenshot saved: ", shot_path, " (", img.get_width(), "x", img.get_height(), ")")
		print("quitting")
		get_tree().quit()
	if quit_after >= 0.0 and uptime >= quit_after:
		print("quitting")
		get_tree().quit()

func _parse_debug_key(name: String) -> Dictionary:
	var keycode := 0
	var unicode := 0
	var shift := false
	var ctrl := false
	for mod in name.split("+"):
		match mod:
			"shift":
				shift = true
			"ctrl":
				ctrl = true
			"space":
				keycode = KEY_SPACE
				unicode = 32
			"enter":
				keycode = KEY_ENTER
				unicode = 13
			"escape":
				keycode = KEY_ESCAPE
				unicode = 27
			"left":
				keycode = KEY_LEFT
			"right":
				keycode = KEY_RIGHT
			"up":
				keycode = KEY_UP
			"down":
				keycode = KEY_DOWN
			"f1":
				keycode = KEY_F1
			"f2":
				keycode = KEY_F2
			"f10":
				keycode = KEY_F10
			"f11":
				keycode = KEY_F11
			"f12":
				keycode = KEY_F12
			_:
				if mod.length() == 1:
					keycode = mod.to_upper().unicode_at(0)
					unicode = keycode
	return {"keycode": keycode, "unicode": unicode, "shift": shift, "ctrl": ctrl}

func _send_input_key(name: String) -> void:
	var info := _parse_debug_key(name)
	var ev := InputEventKey.new()
	ev.pressed = true
	ev.keycode = info["keycode"]
	ev.unicode = info["unicode"]
	ev.ctrl_pressed = info["ctrl"]
	ev.shift_pressed = info["shift"]
	Input.parse_input_event(ev)

func _send_debug_key(name: String) -> void:
	if core == null:
		return
	var info := _parse_debug_key(name)
	core.key_event(info["keycode"], info["unicode"], true, info["ctrl"], info["shift"])

func _input(event: InputEvent) -> void:
	# The settings dialog lives in its own embedded Viewport, which does not
	# receive pad events while the main window owns focus, so forward them.
	if event is InputEventJoypadButton or event is InputEventJoypadMotion:
		_apply_pad_event(event)
		if settings_dialog != null:
			settings_dialog.handle_pad_event(event)

# Runtime pad state from events. Some pads (notably Switch controllers on macOS)
# deliver button events but report no state through Input.is_joy_button_pressed,
# so polling alone leaves the joystick dead.
func _apply_pad_event(event: InputEvent) -> void:
	if event is InputEventJoypadButton:
		var b := event as InputEventJoypadButton
		if b.device >= 0:
			pad_live_device = b.device
		pad_live_buttons[b.button_index] = b.pressed
	elif event is InputEventJoypadMotion:
		var m := event as InputEventJoypadMotion
		if m.device >= 0:
			pad_live_device = m.device
		if m.axis == JOY_AXIS_LEFT_X:
			pad_live_axis.x = m.axis_value
		elif m.axis == JOY_AXIS_LEFT_Y:
			pad_live_axis.y = m.axis_value

func _unhandled_key_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	if dialog_open:
		return

	var key := event as InputEventKey
	if key.pressed and not key.echo:
		if key.keycode == KEY_F10 and key.shift_pressed:
			_toggle_fullscreen()
			get_viewport().set_input_as_handled()
			return
		if key.keycode == KEY_F1 and key.shift_pressed:
			_open_disk_dialog(0)
			get_viewport().set_input_as_handled()
			return
		if key.keycode == KEY_F2 and key.shift_pressed:
			_open_disk_dialog(1)
			get_viewport().set_input_as_handled()
			return
		match key.keycode:
			KEY_F12:
				if key.shift_pressed:
					_on_power()
				else:
					_on_reset()
				get_viewport().set_input_as_handled()
				return
			KEY_PAUSE:
				_on_pause()
				get_viewport().set_input_as_handled()
				return
			KEY_INSERT:
				if key.shift_pressed:
					core.type_text(DisplayServer.clipboard_get())
					get_viewport().set_input_as_handled()
					return

	if cursor_control and (key.keycode == KEY_LEFT or key.keycode == KEY_RIGHT
			or key.keycode == KEY_UP or key.keycode == KEY_DOWN):
		# Cursor control: arrows are consumed as joystick input, not as keystrokes.
		get_viewport().set_input_as_handled()
		return

	if core != null and core.is_running():
		core.key_event(key.keycode, key.unicode, key.pressed, key.ctrl_pressed, key.shift_pressed)
		get_viewport().set_input_as_handled()

func _controller_summary() -> String:
	var pads := Input.get_connected_joypads()
	var lines: Array[String] = []
	lines.append("Controller input: %s" % ("enabled" if controller_enabled else "disabled"))
	lines.append("")
	if pads.is_empty():
		lines.append("No controller detected.")
		lines.append("Connect a gamepad (USB or Bluetooth), then reopen this dialog.")
	else:
		lines.append("Detected %d controller(s):" % pads.size())
		for pad in pads:
			lines.append("  #%d  %s" % [pad, Input.get_joy_name(pad)])
			lines.append("       guid: %s" % Input.get_joy_guid(pad))
		lines.append("")
		lines.append("Open File > Settings > Input to assign buttons.")
		lines.append("")
		for group in TARGET_GROUPS:
			lines.append("%s:" % group["title"])
			for entry in group["targets"]:
				var target: String = entry[0]
				lines.append("  %s <- %s" % [entry[1], binding_label(target)])
	return "\n".join(lines)

func _build_settings_dialog() -> void:
	settings_dialog = SettingsDialogScript.new()
	add_child(settings_dialog)
	settings_dialog.setup(self)
	settings_dialog.hide()

func show_info(title_text: String, body: String) -> void:
	pad_dialog.title = title_text
	pad_dialog.dialog_text = body
	pad_dialog.popup_centered(Vector2i(440, 240))

func _open_settings(tab_index: int = 0) -> void:
	dialog_open = true
	settings_dialog.open(tab_index)

func _open_detect_dialog() -> void:
	pad_dialog.dialog_text = _controller_summary()
	pad_dialog.popup_centered(Vector2i(460, 380))



func _on_menu(id: int) -> void:
	if id == MENU_RECENT_CLEAR:
		_clear_recent_disks()
		return
	match id:
		MENU_INSERT1:
			_open_disk_dialog(0)
		MENU_INSERT2:
			_open_disk_dialog(1)
		MENU_EJECT1:
			_eject(0)
		MENU_EJECT2:
			_eject(1)
		MENU_SWAP:
			_on_swap()
		MENU_QUIT:
			get_tree().quit()
		MENU_RESET:
			_on_reset()
		MENU_POWER:
			_on_power()
		MENU_PAUSE:
			_on_pause()
		MENU_SPEED1:
			speed_option.select(0)
			_on_speed_selected(0)
		MENU_SPEED2:
			speed_option.select(1)
			_on_speed_selected(1)
		MENU_SPEED4:
			speed_option.select(2)
			_on_speed_selected(2)
		MENU_SETTINGS:
			_open_settings(0)
		MENU_CTRL_ENABLE:
			controller_enabled = not controller_enabled
			pad_button_state.clear()
			_save_controller_settings()
			_set_controller_check()
			_log_event("controller input=%s" % str(controller_enabled))
			last_ui_update = -1.0
		MENU_CTRL_DETECT:
			_open_detect_dialog()
		MENU_CTRL_MAP:
			_open_settings(1)
		MENU_CTRL_RESET:
			_reset_button_mapping()
		MENU_COLOR:
			core.set_video_type(4)
			_log_event("video type=4 (color TV)")
		MENU_IDEALIZED:
			core.set_video_type(1)
			_log_event("video type=1 (idealized)")
		MENU_MONO_GREEN:
			core.set_video_type(7)
			_log_event("video type=7 (green)")
		MENU_MONO_AMBER:
			core.set_video_type(6)
			_log_event("video type=6 (amber)")
		MENU_MONO_WHITE:
			core.set_video_type(8)
			_log_event("video type=8 (white)")
		MENU_MONO_TV:
			core.set_video_type(5)
			_log_event("video type=5 (mono TV)")
		MENU_SCANLINES:
			scanlines = not scanlines
			core.set_video_style(1 if scanlines else 0)
			_set_scanline_check()
		MENU_DRIVE_SOUNDS:
			drive_sounds_enabled = not drive_sounds_enabled
			if disk_sound != null:
				disk_sound.set_enabled(drive_sounds_enabled)
			_save_settings()
			_set_drive_sounds_check()
			_log_event("drive sounds=%s" % str(drive_sounds_enabled))
		MENU_FULLSCREEN:
			_toggle_fullscreen()
		MENU_ABOUT:
			about_dialog.popup_centered()
		MENU_LOG_FOLDER:
			OS.shell_open(ProjectSettings.globalize_path("user://"))

func _open_disk_dialog(drive: int) -> void:
	pending_drive = drive
	dialog_open = true
	var start_dir := last_disk_dir
	if start_dir == "" or not DirAccess.dir_exists_absolute(start_dir):
		start_dir = OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
	file_dialog.current_dir = start_dir
	file_dialog.title = "Insert Disk %d" % (drive + 1)
	_log_event("open disk dialog for drive %d (start dir %s)" % [drive + 1, start_dir])
	file_dialog.popup_centered_ratio(0.65)

func _on_file_selected(path: String) -> void:
	dialog_open = false
	_remember_disk_dir(path)
	_remember_disk_path(path)
	var ok: bool = core.insert_disk(pending_drive, path, pending_drive == 0)
	_log_event("insert drive=%d file=%s result=%s action=%s" % [pending_drive + 1, path, str(ok), core.get_last_disk_action()])
	if not ok:
		status_label.text = "Failed to insert disk: %s" % path
		return
	status_label.text = "Inserted %s into drive %d" % [path.get_file(), pending_drive + 1]
	last_ui_update = -1.0

func _on_file_canceled() -> void:
	dialog_open = false

func _eject(drive: int) -> void:
	core.eject_disk(drive)
	_log_event("eject drive=%d" % (drive + 1))
	last_ui_update = -1.0

func _on_swap() -> void:
	core.swap_drives()
	_log_event("swap drives")
	last_ui_update = -1.0

func _on_reset() -> void:
	core.ctrl_reset()
	_log_event("reset (F12): %s" % core.get_last_disk_action())

func _on_power() -> void:
	core.power_cycle()
	_log_event("power cycle: %s" % core.get_last_disk_action())

func _on_pause() -> void:
	core.set_paused(not core.is_paused())
	_log_event("pause=%s" % str(core.is_paused()))

func _on_speed_selected(index: int) -> void:
	var speed := speed_option.get_item_id(index)
	core.set_speed(speed)
	_log_event("speed=%d" % speed)

func _toggle_fullscreen() -> void:
	var win := get_window()
	var mode := DisplayServer.window_get_mode()
	var is_fullscreen := mode == DisplayServer.WINDOW_MODE_FULLSCREEN or mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN

	if not is_fullscreen:
		windowed_size = win.size
		windowed_position = win.position
		has_windowed_geometry = true
		was_maximized = mode == DisplayServer.WINDOW_MODE_MAXIMIZED
		_log_event("enter fullscreen: saved size=%s pos=%s" % [str(windowed_size), str(windowed_position)])
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		win.grab_focus()
		menu_bar.visible = false
		status_bar.visible = false
	else:
		_log_event("leave fullscreen: restoring size=%s pos=%s" % [str(windowed_size), str(windowed_position)])
		if was_maximized:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_MAXIMIZED)
		else:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		menu_bar.visible = true
		status_bar.visible = true
		if not was_maximized:
			_restore_windowed_geometry()
		else:
			_log_event("window restored: maximized")

func _restore_windowed_geometry() -> void:
	var win := get_window()
	if has_windowed_geometry:
		win.size = windowed_size
		win.position = windowed_position
	await get_tree().process_frame
	if has_windowed_geometry:
		win.size = windowed_size
		win.position = windowed_position
		_log_event("window restored: size=%s pos=%s actual=%s/%s" % [str(windowed_size), str(windowed_position), str(win.size), str(win.position)])

func _can_drop_data(_at_position: Vector2, data: Variant) -> bool:
	return data is Dictionary and data.has("files") and not data["files"].is_empty()

func _drop_data(_at_position: Vector2, data: Variant) -> void:
	var files: PackedStringArray = data["files"]
	if files.is_empty():
		return
	var path := files[0]
	_remember_disk_dir(path)
	_remember_disk_path(path)
	var ext := path.get_extension().to_lower()
	if ext in ["dsk", "do", "po", "nib", "woz", "2mg", "2img", "zip", "gz"]:
		if core.insert_disk(0, path, true):
			status_label.text = "Inserted %s into drive 1" % path.get_file()
			last_ui_update = -1.0
		else:
			status_label.text = "Failed to insert disk: %s" % path
