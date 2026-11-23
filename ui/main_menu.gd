extends Control
## RALLY WORLD — main menu.
##
## Transparent Control overlay designed to sit on top of the live 3D garage
## (ui/garage/garage_backdrop.tscn). Owns:
##   • the left-aligned navigation stack with full keyboard/gamepad focus,
##   • the top-right player badge (class / PB / input hints),
##   • a slide-out drawer for GARAGE & TUNING, LEADERBOARDS and SETTINGS.
##
## Focus is grabbed on the first entry in `_ready()`; every focus change animates
## the teal accent bar, the row indent and the chevron nudge.

const NAV_NODES := ["NavPlay", "NavGarage", "NavLeaderboards", "NavSettings", "NavQuit"]
const NAV_ACTIONS := ["play", "garage", "leaderboards", "settings", "quit"]

const TUNING := {
	"GRIP": 0.62,
	"BOOST": 0.74,
	"BRAKES": 0.58,
	"SUSPENSION": 0.66,
	"AERO": 0.48,
	"LIGHTWEIGHT": 0.71,
}

@onready var nav_stack: VBoxContainer = %NavStack
@onready var hint_row: HBoxContainer = %HintRow
@onready var brand_row: Control = %BrandRow
@onready var season_row: Control = %SeasonRow
@onready var badge: PanelContainer = %PlayerBadge
@onready var car_name: Label = %CarName
@onready var car_class: Label = %CarClass
@onready var drive_label: Label = %DriveLabel
@onready var pb_value: Label = %PBValue
@onready var pb_stage: Label = %PBStage
@onready var input_grid: VBoxContainer = %InputGrid

@onready var sheet: PanelContainer = %Sheet
@onready var sheet_scrim: ColorRect = %SheetScrim
@onready var sheet_title: Label = %SheetTitle
@onready var sheet_body: VBoxContainer = %SheetBody
@onready var close_button: Button = %CloseButton

var _nav_buttons: Array[Button] = []
var _focused_nav := 0
var _sheet_open := false
var _sheet_kind := ""


func _ready() -> void:
	_setup_nav()
	_setup_badge()
	_build_hints()
	_hide_sheet_instant()
	close_button.pressed.connect(_close_sheet)
	_animate_intro()

	# Controller / keyboard focus starts on the first entry.
	if not _nav_buttons.is_empty():
		_nav_buttons[0].grab_focus()


# ============================================================================
#  NAVIGATION
# ============================================================================

func _setup_nav() -> void:
	for i in NAV_NODES.size():
		var button := nav_stack.get_node(NAV_NODES[i]) as Button
		var row := button.get_node("Row") as Control
		row.set_meta("base_x", row.offset_left)
		UIFX.ignore_mouse_recursive(button)

		button.focus_entered.connect(_on_nav_focus.bind(i))
		button.focus_exited.connect(_on_nav_blur.bind(i))
		button.pressed.connect(_on_nav_pressed.bind(i))
		button.mouse_entered.connect(_on_nav_hover.bind(i))
		_nav_buttons.append(button)

	# Explicit wrap-around focus chain (up/down cycles, left/right is locked so
	# focus cannot escape into the player badge while browsing).
	var count := _nav_buttons.size()
	for i in count:
		var button := _nav_buttons[i]
		button.focus_neighbor_top = button.get_path_to(_nav_buttons[posmod(i - 1, count)])
		button.focus_neighbor_bottom = button.get_path_to(_nav_buttons[posmod(i + 1, count)])
		button.focus_previous = button.focus_neighbor_top
		button.focus_next = button.focus_neighbor_bottom
		button.focus_neighbor_left = NodePath(".")
		button.focus_neighbor_right = NodePath(".")


func _on_nav_focus(index: int) -> void:
	_focused_nav = index
	var button := _nav_buttons[index]
	var row := button.get_node("Row") as Control
	var index_label := button.get_node("Row/Index") as Label
	var chevron := button.get_node("Row/Chevron") as Control

	UIFX.animate_focus(button, true)
	UIFX.slide_row(row, _row_base(row), true, 12.0)
	index_label.add_theme_color_override("font_color", ThemeManager.AMBER)
	_fade_chevron(chevron, 1.0)


func _on_nav_blur(index: int) -> void:
	var button := _nav_buttons[index]
	var row := button.get_node("Row") as Control
	var index_label := button.get_node("Row/Index") as Label
	var chevron := button.get_node("Row/Chevron") as Control

	UIFX.animate_focus(button, false)
	UIFX.slide_row(row, _row_base(row), false, 12.0)
	index_label.remove_theme_color_override("font_color")
	_fade_chevron(chevron, 0.22)


func _on_nav_hover(index: int) -> void:
	if not _sheet_open and _nav_buttons[index].focus_mode != Control.FOCUS_NONE:
		_nav_buttons[index].grab_focus()


func _on_nav_pressed(index: int) -> void:
	if _sheet_open:
		return
	match NAV_ACTIONS[index]:
		"play":
			ThemeManager.go_to_scene(ThemeManager.SCENE_STAGE_SELECT)
		"garage":
			_open_sheet("garage")
		"leaderboards":
			_open_sheet("leaderboards")
		"settings":
			_open_sheet("settings")
		"quit":
			ThemeManager.quit_game(0.3)


func _row_base(row: Control) -> float:
	return float(row.get_meta("base_x")) if row.has_meta("base_x") else 26.0


func _fade_chevron(chevron: Control, target_alpha: float) -> void:
	var previous: Tween = null
	if chevron.has_meta("chevron_tween"):
		previous = chevron.get_meta("chevron_tween") as Tween
	if previous != null and previous.is_valid():
		previous.kill()
	var tw := chevron.create_tween()
	tw.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_property(chevron, "modulate:a", target_alpha, 0.16)
	chevron.set_meta("chevron_tween", tw)


# ============================================================================
#  PLAYER BADGE
# ============================================================================

func _setup_badge() -> void:
	var car: Dictionary = Rally.CAR
	car_name.text = car["name"]
	car_class.text = "%s · %d HP · %d KG" % [car["class"], car["power_hp"], car["weight_kg"]]
	drive_label.text = car["drivetrain"]

	var best: Dictionary = Rally.get_overall_best()
	pb_value.text = Rally.format_time(best["time"])
	pb_stage.text = "%s  ·  %s" % [best["stage"]["name"], best["stage"]["region"]]

	_add_input_row("PAD", "A / B  —  ACCEPT / BACK")
	_add_input_row("KEY", "ENTER / ESC  —  ACCEPT / BACK")
	_add_input_row("DPAD", "↑ ↓  —  NAVIGATE")


func _add_input_row(key_text: String, action_text: String) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)

	var key := Label.new()
	key.theme_type_variation = &"KickerTeal"
	key.text = key_text
	key.custom_minimum_size = Vector2(48, 0)

	var action := Label.new()
	action.theme_type_variation = &"Micro"
	action.text = action_text
	action.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	row.add_child(key)
	row.add_child(action)
	input_grid.add_child(row)


func _build_hints() -> void:
	_add_hint("↑↓", "NAVIGATE")
	_add_hint("ENTER", "SELECT")
	_add_hint("ESC", "BACK")


func _add_hint(key_text: String, action_text: String) -> void:
	var pill := PanelContainer.new()
	pill.theme_type_variation = &"Chip"

	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 8)

	var key := Label.new()
	key.theme_type_variation = &"ChipLabelTeal"
	key.text = key_text

	var action := Label.new()
	action.theme_type_variation = &"Micro"
	action.text = action_text

	box.add_child(key)
	box.add_child(action)
	pill.add_child(box)
	hint_row.add_child(pill)


# ============================================================================
#  INTRO ANIMATION
# ============================================================================

func _animate_intro() -> void:
	var header_nodes: Array[CanvasItem] = [brand_row, season_row, badge]
	for node in header_nodes:
		node.modulate.a = 0.0

	var tw := create_tween()
	tw.tween_property(brand_row, "modulate:a", 1.0, 0.36).set_trans(Tween.TRANS_SINE)
	tw.tween_property(season_row, "modulate:a", 1.0, 0.3).set_trans(Tween.TRANS_SINE)
	tw.tween_property(badge, "modulate:a", 1.0, 0.4).set_trans(Tween.TRANS_SINE)

	hint_row.modulate.a = 0.0
	var hint_tw := create_tween()
	hint_tw.tween_interval(0.32)
	hint_tw.tween_property(hint_row, "modulate:a", 1.0, 0.3)

	for i in _nav_buttons.size():
		var button := _nav_buttons[i]
		button.modulate.a = 0.0
		var button_tw := button.create_tween()
		button_tw.tween_interval(0.06 + i * 0.055)
		button_tw.tween_property(button, "modulate:a", 1.0, 0.26).set_trans(Tween.TRANS_SINE)


# ============================================================================
#  DRAWER (GARAGE / LEADERBOARDS / SETTINGS)
# ============================================================================

func _open_sheet(kind: String) -> void:
	if _sheet_open:
		return
	_sheet_kind = kind
	_sheet_open = true

	match kind:
		"garage":
			sheet_title.text = "GARAGE & TUNING"
		"leaderboards":
			sheet_title.text = "LEADERBOARDS"
		"settings":
			sheet_title.text = "SETTINGS"

	_build_sheet(kind)

	for button in _nav_buttons:
		button.focus_mode = Control.FOCUS_NONE
	_nav_buttons[_focused_nav].release_focus()

	sheet_scrim.visible = true
	sheet.visible = true
	sheet.modulate.a = 0.0
	var scrim_color := sheet_scrim.color
	scrim_color.a = 0.0
	sheet_scrim.color = scrim_color

	var target := sheet.position
	sheet.position = target + Vector2(56.0, 0.0)

	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(sheet, "modulate:a", 1.0, 0.16)
	tw.tween_property(sheet, "position", target, 0.24) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(sheet_scrim, "color:a", 0.72, 0.2)

	await get_tree().process_frame
	await get_tree().process_frame
	if not is_inside_tree() or not _sheet_open:
		return
	var first := UIFX.first_focusable(sheet_body)
	if first != null:
		first.grab_focus()
	else:
		close_button.grab_focus()


func _close_sheet() -> void:
	if not _sheet_open:
		return
	_sheet_open = false

	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(sheet, "modulate:a", 0.0, 0.13)
	tw.tween_property(sheet_scrim, "color:a", 0.0, 0.13)
	await tw.finished
	if not is_inside_tree():
		return

	sheet.visible = false
	sheet_scrim.visible = false
	for button in _nav_buttons:
		button.focus_mode = Control.FOCUS_ALL
	_nav_buttons[_focused_nav].grab_focus()


func _hide_sheet_instant() -> void:
	sheet.visible = false
	sheet_scrim.visible = false


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		if _sheet_open:
			get_viewport().set_input_as_handled()
			_close_sheet()
		elif not ThemeManager.is_transitioning():
			get_viewport().set_input_as_handled()
			ThemeManager.alert("PRESS ENTER TO DEPLOY")


func _build_sheet(kind: String) -> void:
	UIFX.clear_children(sheet_body)
	match kind:
		"garage":
			_build_garage_sheet()
		"leaderboards":
			_build_leaderboard_sheet()
		"settings":
			_build_settings_sheet()


func _build_garage_sheet() -> void:
	var car: Dictionary = Rally.CAR
	_add_section("POWERTRAIN")
	_add_spec("ENGINE", car["engine"])
	_add_spec("POWER", "%d HP" % car["power_hp"])
	_add_spec("TORQUE", "%d NM" % car["torque_nm"])
	_add_spec("WEIGHT", "%d KG" % car["weight_kg"])
	_add_spec("POWER / WEIGHT", "%d HP/T" % Rally.power_to_weight(car))
	_add_spec("DRIVETRAIN", car["drivetrain"])
	_add_spec("GEARBOX", car["gearbox"])
	_add_spec("0-100 KM/H", "%.1f S" % car["zero_100"])
	_add_spec("TOP SPEED", "%d KM/H" % car["top_speed_kmh"])
	_add_spec("SEASON", str(car["year"]))

	_add_divider()
	_add_section("CURRENT SETUP")
	for key in TUNING:
		_add_stat_row(key, float(TUNING[key]))

	_add_divider()
	_add_section("LIVERY")
	var note := Label.new()
	note.theme_type_variation = &"Micro"
	note.text = "TEAL / SLATE  ·  #%s  ·  DRIVER E. LINDQVIST" % car["number"]
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sheet_body.add_child(note)


func _build_leaderboard_sheet() -> void:
	_add_section("STAGE RECORDS")
	var total := 0.0
	for i in Rally.get_stage_count():
		var stage: Dictionary = Rally.STAGES[i]
		var pb := Rally.get_personal_best(stage["id"])
		total += pb
		_add_record_row(stage, pb)

	_add_divider()
	_add_spec("TOTAL STAGE TIME", Rally.format_time(total), ThemeManager.AMBER)
	_add_spec("CAREER RANK", "SILVER II", ThemeManager.TEXT)
	_add_spec("STAGES COMPLETED", "%d / %d" % [Rally.get_stage_count(), Rally.get_stage_count()])


func _build_settings_sheet() -> void:
	_add_section("DISPLAY")
	var mode_button := _add_action_row(
		"DISPLAY MODE",
		"FULLSCREEN" if ThemeManager.is_fullscreen() else "WINDOWED"
	)
	mode_button.pressed.connect(func() -> void:
		ThemeManager.toggle_fullscreen()
		mode_button.text = "FULLSCREEN" if ThemeManager.is_fullscreen() else "WINDOWED")

	_add_slider_row(
		"UI SCALE", 0.8, 1.4, 0.05, ThemeManager.get_ui_scale(),
		func(v: float) -> String: return "%d%%" % roundi(v * 100.0),
		func(v: float) -> void: ThemeManager.set_ui_scale(v)
	)

	_add_divider()
	_add_section("AUDIO")
	var master_db := AudioServer.get_bus_volume_db(0)
	_add_slider_row(
		"MASTER VOLUME", 0.0, 1.0, 0.01, db_to_linear(master_db),
		func(v: float) -> String: return "%d%%" % roundi(v * 100.0),
		func(v: float) -> void:
			AudioServer.set_bus_volume_db(0, linear_to_db(maxf(v, 0.0001)))
	)

	_add_divider()
	_add_section("CONTROLS")
	_add_spec("ACCEPT", "ENTER / PAD A")
	_add_spec("BACK", "ESC / PAD B")
	_add_spec("PAUSE", "ESC")
	_add_spec("HUD TOGGLE", "F1")


# ------------------------------------------------------------ sheet widgets ---

func _add_section(title: String) -> void:
	var label := Label.new()
	label.theme_type_variation = &"KickerAmber"
	label.text = title
	sheet_body.add_child(label)


func _add_divider() -> void:
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 4)
	sheet_body.add_child(spacer)
	var rule := HSeparator.new()
	sheet_body.add_child(rule)


func _add_spec(label_text: String, value_text: String, value_color: Color = ThemeManager.TEXT) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)

	var label := Label.new()
	label.theme_type_variation = &"RowLabel"
	label.text = label_text
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var value := Label.new()
	value.theme_type_variation = &"Mono"
	value.text = value_text
	value.add_theme_color_override("font_color", value_color)

	row.add_child(label)
	row.add_child(value)
	sheet_body.add_child(row)


func _add_record_row(stage: Dictionary, pb: float) -> void:
	var medal := Rally.medal_for(stage, pb)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)

	var dot := ColorRect.new()
	dot.color = Rally.medal_color(medal)
	dot.custom_minimum_size = Vector2(4, 34)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER

	var text_box := VBoxContainer.new()
	text_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_box.add_theme_constant_override("separation", 0)

	var name_label := Label.new()
	name_label.theme_type_variation = &"RowLabel"
	name_label.text = stage["name"]

	var region_label := Label.new()
	region_label.theme_type_variation = &"Micro"
	region_label.text = "%s  ·  %s" % [stage["region"], stage["surface"]]

	text_box.add_child(name_label)
	text_box.add_child(region_label)

	var time_label := Label.new()
	time_label.theme_type_variation = &"MonoAmber"
	time_label.text = Rally.format_time(pb)
	time_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER

	row.add_child(dot)
	row.add_child(text_box)
	row.add_child(time_label)
	sheet_body.add_child(row)


func _add_stat_row(label_text: String, value: float) -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 3)

	var head := HBoxContainer.new()
	var label := Label.new()
	label.theme_type_variation = &"RowLabel"
	label.text = label_text
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var value_label := Label.new()
	value_label.theme_type_variation = &"MonoMuted"
	value_label.text = "%d%%" % roundi(value * 100.0)

	head.add_child(label)
	head.add_child(value_label)

	var bar := ProgressBar.new()
	bar.theme_type_variation = &"GripBar"
	bar.show_percentage = false
	bar.min_value = 0.0
	bar.max_value = 1.0
	bar.value = value
	bar.custom_minimum_size = Vector2(0, 8)

	box.add_child(head)
	box.add_child(bar)
	sheet_body.add_child(box)


func _add_action_row(label_text: String, button_text: String) -> Button:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)

	var label := Label.new()
	label.theme_type_variation = &"RowLabel"
	label.text = label_text
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER

	var button := Button.new()
	button.theme_type_variation = &"SegButton"
	button.text = button_text
	button.custom_minimum_size = Vector2(160, 0)

	row.add_child(label)
	row.add_child(button)
	sheet_body.add_child(row)
	return button


func _add_slider_row(label_text: String, min_value: float, max_value: float, step_value: float,
		value: float, formatter: Callable, on_change: Callable) -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)

	var head := HBoxContainer.new()
	var label := Label.new()
	label.theme_type_variation = &"RowLabel"
	label.text = label_text
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var value_label := Label.new()
	value_label.theme_type_variation = &"Mono"
	value_label.text = str(formatter.call(value))

	head.add_child(label)
	head.add_child(value_label)

	var slider := HSlider.new()
	slider.min_value = min_value
	slider.max_value = max_value
	slider.step = step_value
	slider.value = value
	slider.custom_minimum_size = Vector2(0, 22)
	slider.value_changed.connect(func(v: float) -> void:
		value_label.text = str(formatter.call(v))
		on_change.call(v))

	box.add_child(head)
	box.add_child(slider)
	sheet_body.add_child(box)
