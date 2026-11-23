class_name StageCompleteScreen
extends Control
## RALLY WORLD — pause & stage-complete summary.
##
## One scene, two modes:
##   show_pause()          → blurred overlay with RESUME / RETRY / MAIN MENU
##   show_result(result)    → medal, final time, sector deltas and stats
##
## Used as an overlay by rally_hud.gd (instantiated as a child), and also
## runnable on its own: when it is the current scene it opens straight into the
## summary using the last recorded run (or a preview result).

signal resume_requested
signal retry_requested
signal next_requested
signal menu_requested

enum Mode { PAUSE, RESULT }

@onready var sheet: PanelContainer = %Sheet
@onready var blur_rect: ColorRect = %BlurRect
@onready var header_kicker: Label = %HeaderKicker
@onready var header_sub: Label = %HeaderSub
@onready var header_hint: Label = %HeaderHint

@onready var medal_column: VBoxContainer = %MedalColumn
@onready var medal_badge: MedalBadge = %MedalBadge
@onready var medal_name: Label = %MedalName
@onready var medal_sub: Label = %MedalSub
@onready var pb_chip: PanelContainer = %PBChip
@onready var divider: VSeparator = %Divider

@onready var result_block: VBoxContainer = %ResultBlock
@onready var final_time: Label = %FinalTime
@onready var delta_gold: Label = %DeltaGold
@onready var sector_list: VBoxContainer = %SectorList
@onready var stats_row: HBoxContainer = %StatsRow
@onready var pause_block: VBoxContainer = %PauseBlock

@onready var service_row: HBoxContainer = %ServiceRow
@onready var service_label: Label = %ServiceLabel
@onready var repair_button: Button = %RepairButton

@onready var resume_button: Button = %ResumeButton
@onready var retry_button: Button = %RetryButton
@onready var next_button: Button = %NextButton
@onready var menu_button: Button = %MenuButton

var _mode := Mode.RESULT
var _blur_material: ShaderMaterial
var _reveal_tween: Tween
var _assist_built := false


func _ready() -> void:
	visible = false
	_blur_material = blur_rect.material as ShaderMaterial
	_set_blur_lod(0.0)

	resume_button.pressed.connect(func() -> void: resume_requested.emit())
	retry_button.pressed.connect(func() -> void: retry_requested.emit())
	next_button.pressed.connect(func() -> void: next_requested.emit())
	menu_button.pressed.connect(func() -> void: menu_requested.emit())
	repair_button.pressed.connect(_repair)

	for button in [resume_button, retry_button, next_button, menu_button, repair_button]:
		button.focus_mode = Control.FOCUS_ALL
		button.mouse_entered.connect(button.grab_focus)

	# Standalone preview (F6 on this scene): present the last run immediately.
	if get_tree().current_scene == self:
		call_deferred("show_result", Rally.get_result())


# ============================================================================
#  PUBLIC
# ============================================================================

func show_pause() -> void:
	_mode = Mode.PAUSE
	_apply_pause()
	_reveal()


func show_result(result: Dictionary) -> void:
	_mode = Mode.RESULT
	_apply_result(result)
	_reveal()


func hide_screen() -> void:
	if _reveal_tween != null and _reveal_tween.is_valid():
		_reveal_tween.kill()

	var tw := create_tween()
	tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.set_parallel(true)
	tw.tween_property(sheet, "modulate:a", 0.0, 0.14)
	tw.tween_method(_set_blur_lod, _get_blur_lod(), 0.0, 0.16)
	await tw.finished
	visible = false


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		if _mode == Mode.PAUSE:
			resume_requested.emit()
		else:
			menu_requested.emit()
		return

	# Keyboard / pad navigation is handled here rather than relying on focus
	# neighbours: the sheet opens while the tree is paused, and this path works
	# whether or not a Control managed to take focus.
	var chain := _button_chain()
	if chain.is_empty():
		return
	if event.is_action_pressed("ui_right"):
		get_viewport().set_input_as_handled()
		_cycle_focus(chain, 1)
	elif event.is_action_pressed("ui_left"):
		get_viewport().set_input_as_handled()
		_cycle_focus(chain, -1)
	elif event.is_action_pressed("ui_accept"):
		get_viewport().set_input_as_handled()
		var owner := get_viewport().gui_get_focus_owner()
		if owner != null and chain.has(owner):
			(owner as Button).pressed.emit()
		else:
			(chain[0] as Button).pressed.emit()


func _button_chain() -> Array[Button]:
	var chain: Array[Button] = []
	if resume_button.visible:
		chain.append(resume_button)
	if retry_button.visible:
		chain.append(retry_button)
	if repair_button.visible and not repair_button.disabled:
		chain.append(repair_button)
	if next_button.visible:
		chain.append(next_button)
	if menu_button.visible:
		chain.append(menu_button)
	return chain


func _cycle_focus(chain: Array[Button], step: int) -> void:
	var owner := get_viewport().gui_get_focus_owner() as Button
	var index := chain.find(owner)
	index = 0 if index < 0 else posmod(index + step, chain.size())
	chain[index].grab_focus()


# ============================================================================
#  MODES
# ============================================================================

func _apply_result(result: Dictionary) -> void:
	var stage: Dictionary = result["stage"]
	var medal := str(result["medal"])

	header_kicker.text = "STAGE COMPLETE"
	header_sub.text = "%s  ·  %s" % [stage["name"], stage["surface"]]
	header_hint.text = "ESC  ·  MAIN MENU"

	result_block.visible = true
	pause_block.visible = false
	service_row.visible = true
	_refresh_service()
	medal_column.visible = true
	divider.visible = true
	resume_button.visible = false
	next_button.visible = true

	medal_badge.set_medal(medal)
	medal_name.text = "%s MEDAL" % (medal.to_upper() if medal != "none" else "NO")
	medal_name.add_theme_color_override("font_color", Rally.medal_color(medal))

	var delta := float(result["delta_gold"])
	medal_sub.text = _medal_caption(medal, delta)
	medal_sub.add_theme_color_override("font_color",
		ThemeManager.EMERALD if delta <= 0.0 else ThemeManager.TEXT_MUTED)

	pb_chip.visible = bool(result["personal_best"])

	final_time.text = Rally.format_time(float(result["time"]))
	delta_gold.text = "GOLD %s" % Rally.format_delta(delta)
	delta_gold.theme_type_variation = &"DeltaPositive" if delta <= 0.0 else &"DeltaNegative"

	_build_sectors(result["sectors"])
	_build_stats(result)


func _apply_pause() -> void:
	var stage: Dictionary = Rally.get_stage()
	header_kicker.text = "STAGE PAUSED"
	header_sub.text = "%s  ·  %s  ·  %.1f KM" % [
		stage["name"], stage["surface"], stage["length_km"]
	]
	header_hint.text = "ESC  ·  RESUME   ·   R  ·  RESPAWN"

	result_block.visible = false
	pause_block.visible = true
	service_row.visible = false
	medal_column.visible = false
	divider.visible = false
	resume_button.visible = true
	next_button.visible = false

	if not _assist_built:
		_assist_built = true
		_build_assist_controls()
	_refresh_assist_controls()


## Driving aids live on the pause sheet so the handling model can be dialled in
## mid-stage without a separate settings screen.
func _build_assist_controls() -> void:
	var rule := HSeparator.new()
	pause_block.add_child(rule)

	var kicker := Label.new()
	kicker.theme_type_variation = &"KickerAmber"
	kicker.text = "DRIVING AIDS  ·  LIVE"
	kicker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pause_block.add_child(kicker)

	for entry in [["COUNTER-STEER", "countersteer"], ["TRACTION", "traction"], ["ABS", "abs"]]:
		_add_assist_slider(str(entry[0]), str(entry[1]))

	var note_row := HBoxContainer.new()
	note_row.add_theme_constant_override("separation", 10)
	var note_label := Label.new()
	note_label.theme_type_variation = &"RowLabel"
	note_label.text = "PACENOTE LEAD"
	note_label.custom_minimum_size = Vector2(150, 0)
	note_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	note_row.add_child(note_label)

	var group := ButtonGroup.new()
	for option in ["EARLY", "NORMAL", "LATE"]:
		var button := Button.new()
		button.theme_type_variation = &"SegButton"
		button.text = option
		button.toggle_mode = true
		button.button_group = group
		button.focus_mode = Control.FOCUS_NONE
		button.set_meta("note_option", option)
		button.pressed.connect(func() -> void: Rally.set_assist("notes", option))
		note_row.add_child(button)
	pause_block.add_child(note_row)


func _add_assist_slider(title: String, key: String) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)

	var label := Label.new()
	label.theme_type_variation = &"RowLabel"
	label.text = title
	label.custom_minimum_size = Vector2(150, 0)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var slider := HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 1.0
	slider.step = 0.05
	slider.value = float(Rally.assists.get(key, 0.5))
	slider.custom_minimum_size = Vector2(210, 0)
	slider.focus_mode = Control.FOCUS_NONE
	slider.set_meta("assist_key", key)

	var value := Label.new()
	value.theme_type_variation = &"MonoMuted"
	value.custom_minimum_size = Vector2(46, 0)
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value.text = "%d%%" % roundi(slider.value * 100.0)

	slider.value_changed.connect(func(v: float) -> void:
		Rally.set_assist(key, v)
		value.text = "%d%%" % roundi(v * 100.0))

	row.add_child(label)
	row.add_child(slider)
	row.add_child(value)
	pause_block.add_child(row)


func _refresh_assist_controls() -> void:
	var current := str(Rally.assists.get("notes", "NORMAL"))
	for row in pause_block.get_children():
		if row is Button:
			continue
		for node in row.get_children():
			if node is HSlider and node.has_meta("assist_key"):
				node.set_value_no_signal(float(Rally.assists.get(str(node.get_meta("assist_key")), 0.5)))
			elif node is Button and node.has_meta("note_option"):
				node.button_pressed = str(node.get_meta("note_option")) == current


func _medal_caption(medal: String, delta_to_gold: float) -> String:
	if medal == "gold":
		return "GOLD TARGET BEATEN BY %s" % Rally.format_time(absf(delta_to_gold))
	if medal == "none":
		return "NO MEDAL  ·  %s FROM GOLD" % Rally.format_delta(delta_to_gold)
	return "%s MEDAL  ·  %s FROM GOLD" % [medal.to_upper(), Rally.format_delta(delta_to_gold)]


# ============================================================================
#  RESULT CONTENT
# ============================================================================

## Between stages the car can be rebuilt here, so one bad stage never leaves
## the player stuck with a wrecked car for the rest of the event.
func _refresh_service() -> void:
	var damage := Rally.stage_damage
	var damaged := damage > 0.5
	repair_button.disabled = not damaged
	service_label.text = ("SERVICE PARK · DAMAGE %d%% CARRIES OVER" % roundi(damage)
		if damaged else "SERVICE PARK · CAR READY")
	service_label.remove_theme_color_override("font_color")
	if damaged:
		service_label.add_theme_color_override("font_color",
			ThemeManager.ROSE if damage >= 60.0 else ThemeManager.AMBER)


func _repair() -> void:
	Rally.service_repair()
	_refresh_service()
	service_label.add_theme_color_override("font_color", ThemeManager.EMERALD)


func _build_sectors(sectors: Array) -> void:
	UIFX.clear_children(sector_list)
	for entry in sectors:
		var sector: Dictionary = entry
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		row.custom_minimum_size = Vector2(0, 26)

		var name_label := Label.new()
		name_label.theme_type_variation = &"RowLabel"
		name_label.text = str(sector["name"])
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER

		var time_label := Label.new()
		time_label.theme_type_variation = &"Mono"
		time_label.text = Rally.format_time(float(sector["time"]))
		time_label.custom_minimum_size = Vector2(104, 0)
		time_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

		var delta := float(sector["delta"])
		var delta_label := Label.new()
		delta_label.theme_type_variation = &"DeltaPositive" if delta < 0.0 else &"DeltaNegative"
		delta_label.text = Rally.format_delta(delta)
		delta_label.custom_minimum_size = Vector2(84, 0)
		delta_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

		row.add_child(name_label)
		row.add_child(time_label)
		row.add_child(delta_label)
		sector_list.add_child(row)


func _build_stats(result: Dictionary) -> void:
	UIFX.clear_children(stats_row)

	var stage: Dictionary = result["stage"]
	var time := maxf(float(result["time"]), 0.001)
	var average := float(stage["length_km"]) / (time / 3600.0)
	var best_sectors := 0
	for entry in result["sectors"]:
		var sector: Dictionary = entry
		if float(sector["delta"]) < 0.0:
			best_sectors += 1

	stats_row.add_child(_stat_block("TOP SPEED", "%d KM/H" % roundi(float(result["top_speed"])), ThemeManager.TEAL))
	stats_row.add_child(_stat_block("AVERAGE", "%d KM/H" % roundi(average), ThemeManager.TEXT))
	stats_row.add_child(_stat_block("SECTORS WON", "%d / %d" % [best_sectors, result["sectors"].size()], ThemeManager.AMBER))


func _stat_block(label_text: String, value_text: String, color: Color) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 0)

	var label := Label.new()
	label.theme_type_variation = &"Kicker"
	label.text = label_text

	var value := Label.new()
	value.theme_type_variation = &"Mono"
	value.text = value_text
	value.add_theme_color_override("font_color", color)

	box.add_child(label)
	box.add_child(value)
	return box


# ============================================================================
#  REVEAL / DISMISS
# ============================================================================

## The sheet is made visible immediately: this runs while the tree is paused,
## so nothing may depend on an awaited frame or a bound tween to appear.
func _reveal() -> void:
	visible = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	_focus_primary()

	_set_blur_lod(2.4)
	sheet.modulate.a = 1.0
	sheet.pivot_offset = sheet.size * 0.5
	sheet.scale = Vector2(0.97, 0.97)
	medal_badge.pivot_offset = medal_badge.size * 0.5
	medal_badge.scale = Vector2(0.82, 0.82)

	if _reveal_tween != null and _reveal_tween.is_valid():
		_reveal_tween.kill()

	_reveal_tween = create_tween()
	_reveal_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_reveal_tween.set_parallel(true)
	_reveal_tween.tween_property(sheet, "scale", Vector2.ONE, 0.26) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

	if _mode == Mode.RESULT:
		_reveal_tween.tween_property(medal_badge, "scale", Vector2.ONE, 0.5) \
			.set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)


func _focus_primary() -> void:
	var chain: Array[Button] = []
	if _mode == Mode.PAUSE:
		chain.append(resume_button)
	chain.append(retry_button)
	if _mode == Mode.RESULT:
		chain.append(next_button)
	chain.append(menu_button)

	var count := chain.size()
	for i in count:
		var button := chain[i]
		button.focus_neighbor_left = button.get_path_to(chain[posmod(i - 1, count)])
		button.focus_neighbor_right = button.get_path_to(chain[posmod(i + 1, count)])
		button.focus_neighbor_top = button.get_path_to(button)
		button.focus_neighbor_bottom = button.get_path_to(button)

	var primary := next_button if _mode == Mode.RESULT else resume_button
	primary.grab_focus()


func _set_blur_lod(value: float) -> void:
	if _blur_material != null:
		_blur_material.set_shader_parameter("blur_lod", value)


func _get_blur_lod() -> float:
	if _blur_material == null:
		return 0.0
	return float(_blur_material.get_shader_parameter("blur_lod"))
