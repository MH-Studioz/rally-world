extends Control
## RALLY WORLD — in-race rally HUD.
##
## Public API driven by `rally_car.gd` / `stage_manager.gd`:
##   update_speed_and_gear(speed_kmh, gear, rpm)   # gear: -1 = R, 0 = N, 1..6
##   show_pacenote(severity, direction, note_text) # direction: -1 L, 0 straight, 1 R
##   update_timer(time_sec, progress_ratio)
##   show_sector_delta(delta_sec)                  # negative = faster (green)
##   set_stage_info(stage_name, stage_index, total_stages)
##   reset_stage()
##
## The HUD never consumes gameplay input (mouse_filter IGNORE everywhere) and
## only listens for ESC to raise the pause overlay.

signal pause_requested
signal stage_restart_requested
signal next_stage_requested

const COMPLETE_SCENE := preload("res://ui/stage_complete.tscn")
const MAX_RPM := 8000.0
const REDLINE_RPM := 6800.0
const GEAR_LABELS := ["R", "N", "1", "2", "3", "4", "5", "6"]
const NOTE_QUEUE_LIMIT := 4

@onready var pacenote_banner: PanelContainer = %PacenoteBanner
@onready var severity_label: Label = %SeverityLabel
@onready var direction_arrow: ArrowIcon = %DirectionArrow
@onready var note_label: Label = %NoteLabel
@onready var hazard_row: HBoxContainer = %HazardRow
@onready var distance_label: Label = %DistanceLabel

@onready var stage_kicker: Label = %MiniKicker
@onready var stage_name: Label = %MiniName
@onready var co_driver: Label = %CoDriverName

@onready var timer_label: Label = %TimerLabel
@onready var delta_label: Label = %DeltaLabel
@onready var sector_chip: Label = %SectorChipLabel
@onready var stage_progress: StageProgress = %StageProgress
@onready var foot_km: Label = %FootKm

@onready var speed_label: Label = %SpeedLabel
@onready var gear_label: Label = %GearLabel
@onready var rpm_strip: RpmStrip = %RpmStrip
@onready var rpm_value: Label = %RpmValue
@onready var damage_value: Label = %DamageValue
@onready var max_label: Label = %MaxLabel

var _severity_box: PanelContainer
var _severity_style: StyleBoxFlat

var _display_speed := 0.0
var _target_speed := 0.0
var _display_rpm := 0.0
var _target_rpm := 0.0
var _last_speed_int := -1
var _last_km_text := ""
var _stage_length_km := 12.4
var _timer := 0.0
var _progress := 0.0
var _sector_index := 0
var _paused := false
var _redlining := false
var _redline_tween: Tween

var _note_queue: Array[Dictionary] = []
var _note_active := false
var _note_tween: Tween
var _note_serial := 0

var _overlay: StageCompleteScreen
var _alert_label: Label
var _alert_tween: Tween


func _ready() -> void:
	# The HUD is embedded in gameplay scenes (often under a CanvasLayer), which
	# is outside the root Window's Control chain, so it owns the theme itself.
	theme = ThemeManager.theme
	get_tree().paused = false

	_severity_box = pacenote_banner.get_node("BannerRow/SeverityBox") as PanelContainer
	var themed := _severity_box.get_theme_stylebox("panel")
	if themed is StyleBoxFlat:
		_severity_style = themed.duplicate() as StyleBoxFlat
		_severity_box.add_theme_stylebox_override("panel", _severity_style)

	rpm_strip.max_rpm = MAX_RPM
	rpm_strip.redline_rpm = REDLINE_RPM
	stage_progress.set_progress(0.0, true)
	delta_label.visible = false

	var index := Rally.selected_stage
	var stage: Dictionary = Rally.get_stage(index)
	_stage_length_km = float(stage["length_km"])
	set_stage_info(stage["name"], index, Rally.get_stage_count())
	reset_stage()


func _process(delta: float) -> void:
	if _paused:
		return

	# Instruments are smoothed so the readouts never snap frame to frame.
	var speed_alpha := 1.0 - exp(-delta * 9.0)
	_display_speed = lerpf(_display_speed, _target_speed, speed_alpha)
	_display_rpm = lerpf(_display_rpm, _target_rpm, 1.0 - exp(-delta * 14.0))
	_apply_instruments()


# ============================================================================
#  PUBLIC API
# ============================================================================

## speed_kmh: 0..999 · gear: -1 = R, 0 = N, 1..6 · rpm: 0..8000
func update_speed_and_gear(speed_kmh: float, gear: int, rpm: float) -> void:
	_target_speed = clampf(speed_kmh, 0.0, 999.0)
	_target_rpm = clampf(rpm, 0.0, MAX_RPM)

	var index := clampi(gear + 1, 0, GEAR_LABELS.size() - 1)
	var label: String = GEAR_LABELS[index]
	if gear_label.text != label:
		gear_label.text = label
		var color := ThemeManager.AMBER
		if gear < 0:
			color = ThemeManager.ROSE
		elif gear == 0:
			color = ThemeManager.TEXT_MUTED
		gear_label.add_theme_color_override("font_color", color)


## damage_pct: 0..100 — engine + suspension wear from impacts.
func set_damage(damage_pct: float) -> void:
	var value := clampi(roundi(damage_pct), 0, 100)
	var text := "DMG %d%%" % value
	if damage_value.text != text:
		damage_value.text = text
		damage_value.remove_theme_color_override("font_color")
		if value >= 60:
			damage_value.add_theme_color_override("font_color", ThemeManager.ROSE)
		elif value >= 25:
			damage_value.add_theme_color_override("font_color", ThemeManager.AMBER)


## severity 1..6 · direction -1 left / 0 straight / 1 right
func show_pacenote(severity: int, direction: int, note_text: String,
		hazards: Array = [], distance_m: int = -1) -> void:
	var note := {
		"severity": clampi(severity, 1, 6),
		"direction": clampi(direction, -1, 1),
		"text": note_text.to_upper(),
		"hazards": hazards.duplicate(),
		"distance": distance_m,
	}
	if _note_queue.size() >= NOTE_QUEUE_LIMIT:
		_note_queue.pop_front()
	_note_queue.append(note)
	if not _note_active:
		_show_next_note()


func update_timer(time_sec: float, progress_ratio: float) -> void:
	_timer = maxf(time_sec, 0.0)
	timer_label.text = Rally.format_time(_timer)

	_progress = clampf(progress_ratio, 0.0, 1.0)
	stage_progress.set_progress(_progress, true)

	var sector := clampi(int(_progress * 3.0), 0, 2)
	if sector != _sector_index:
		_sector_index = sector
		sector_chip.text = "S%d" % (sector + 1)

	var remaining := _stage_length_km * (1.0 - _progress)
	var km_text := "%.1f KM" % remaining
	if km_text != _last_km_text:
		_last_km_text = km_text
		foot_km.text = km_text


## Negative = faster than the reference split (green), positive = slower (red).
func show_sector_delta(delta_sec: float) -> void:
	delta_label.visible = true
	delta_label.text = Rally.format_delta(delta_sec)
	delta_label.theme_type_variation = &"DeltaPositive" if delta_sec < 0.0 else &"DeltaNegative"
	delta_label.pivot_offset = delta_label.size * 0.5
	delta_label.modulate.a = 0.0
	delta_label.scale = Vector2(0.9, 0.9)

	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(delta_label, "modulate:a", 1.0, 0.14)
	tw.tween_property(delta_label, "scale", Vector2.ONE, 0.24) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.chain().tween_interval(1.5)
	tw.chain().tween_property(delta_label, "modulate:a", 0.0, 0.32)


func set_stage_info(display_name: String, stage_index: int, total_stages: int) -> void:
	stage_kicker.text = "STAGE %02d / %02d" % [stage_index + 1, total_stages]
	stage_name.text = display_name.to_upper()
	co_driver.text = Rally.CO_DRIVER
	foot_km.text = "%.1f KM" % _stage_length_km
	max_label.text = "MAX %d" % int(Rally.CAR["top_speed_kmh"])
	_last_km_text = ""


func reset_stage() -> void:
	_note_serial += 1
	if _note_tween != null and _note_tween.is_valid():
		_note_tween.kill()
	_note_queue.clear()
	_note_active = false
	pacenote_banner.visible = false

	_timer = 0.0
	_progress = 0.0
	_sector_index = 0
	sector_chip.text = "S1"
	timer_label.text = "00:00.000"
	delta_label.visible = false

	if _alert_label != null:
		_alert_label.modulate.a = 0.0

	_target_speed = 0.0
	_display_speed = 0.0
	_target_rpm = 0.0
	_display_rpm = 0.0
	_last_speed_int = -1
	speed_label.text = "0"
	gear_label.text = "N"
	gear_label.add_theme_color_override("font_color", ThemeManager.TEXT_MUTED)
	rpm_strip.set_rpm(0.0)
	rpm_value.text = "0"
	stage_progress.set_progress(0.0, true)
	_set_redline(false)


## Transient line under the pacenote banner, e.g. "RESPAWN AT SPLIT".
func alert(text: String) -> void:
	if _alert_label == null:
		_alert_label = Label.new()
		_alert_label.name = "AlertLabel"
		_alert_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_alert_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_alert_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_alert_label.add_theme_font_override("font", ThemeManager.font_display)
		_alert_label.add_theme_font_size_override("font_size", 18)
		_alert_label.add_theme_color_override("font_color", ThemeManager.TEXT_MUTED)
		_alert_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
		_alert_label.offset_left = -320.0
		_alert_label.offset_right = 320.0
		_alert_label.offset_top = 214.0
		_alert_label.offset_bottom = 248.0
		add_child(_alert_label)
	_alert_label.text = text.to_upper()
	_alert_label.modulate.a = 1.0
	if _alert_tween != null and _alert_tween.is_valid():
		_alert_tween.kill()
	_alert_tween = create_tween()
	_alert_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_alert_tween.tween_interval(1.1)
	_alert_tween.tween_property(_alert_label, "modulate:a", 0.0, 0.45)


## Presents the blur/result overlay. Accepts a dictionary from Rally.make_result().
func show_stage_result(result: Dictionary) -> void:
	_paused = true
	var overlay := _ensure_overlay()
	get_tree().paused = true
	overlay.show_result(result)
	pause_requested.emit()


# ============================================================================
#  INSTRUMENTS
# ============================================================================

func _apply_instruments() -> void:
	var speed_int := int(round(_display_speed))
	if speed_int != _last_speed_int:
		_last_speed_int = speed_int
		speed_label.text = str(speed_int)

	var rpm_int := int(round(_display_rpm))
	rpm_strip.set_rpm(_display_rpm)
	rpm_value.text = "%d" % rpm_int

	_set_redline(_display_rpm >= REDLINE_RPM)


func _set_redline(active: bool) -> void:
	if active == _redlining:
		return
	_redlining = active

	speed_label.theme_type_variation = &"SpeedValueMax" if active else &"SpeedValue"

	if _redline_tween != null and _redline_tween.is_valid():
		_redline_tween.kill()
	if not active:
		speed_label.modulate = Color.WHITE
		gear_label.modulate = Color.WHITE
		return

	_redline_tween = create_tween()
	_redline_tween.set_loops()
	_redline_tween.set_trans(Tween.TRANS_SINE)
	_redline_tween.tween_property(speed_label, "modulate", Color(1, 0.62, 0.62, 1), 0.09)
	_redline_tween.tween_property(speed_label, "modulate", Color.WHITE, 0.09)


# ============================================================================
#  PACENOTES
# ============================================================================

func _show_next_note() -> void:
	if _note_queue.is_empty() or _paused:
		_note_active = false
		return

	_note_active = true
	var note: Dictionary = _note_queue.pop_front()
	_apply_note(note)
	_present_note(note)


func _apply_note(note: Dictionary) -> void:
	var severity := int(note["severity"])
	var color := _severity_color(severity)

	severity_label.text = str(severity)
	severity_label.add_theme_color_override("font_color", color)
	if _severity_style != null:
		_severity_style.border_color = Color(color, 0.9)
		_severity_style.bg_color = Color(color, 0.16)
		_severity_style.shadow_color = Color(color, 0.25)

	direction_arrow.set_direction(int(note["direction"]))
	direction_arrow.set_tint(color)
	note_label.text = str(note["text"])

	var distance := int(note["distance"])
	if distance <= 0:
		distance = 200 - severity * 22
	distance_label.text = str(maxi(distance, 10))

	UIFX.clear_children(hazard_row)
	for hazard in note["hazards"]:
		_add_hazard_tag(str(hazard))


func _present_note(note: Dictionary) -> void:
	pacenote_banner.visible = true
	pacenote_banner.modulate.a = 0.0
	pacenote_banner.scale = Vector2(0.96, 0.96)
	pacenote_banner.pivot_offset = pacenote_banner.size * 0.5

	# The banner grows downward from its top anchor, so it is always fully on
	# screen at rest; the intro only slides it a little way down.
	var rest_y := pacenote_banner.offset_top
	pacenote_banner.position.y = rest_y - 22.0

	var severity_box := _severity_box
	severity_box.pivot_offset = severity_box.size * 0.5
	severity_box.scale = Vector2(0.7, 0.7)

	var serial := _note_serial
	if _note_tween != null and _note_tween.is_valid():
		_note_tween.kill()
	_note_tween = create_tween()
	_note_tween.set_parallel(true)
	_note_tween.tween_property(pacenote_banner, "modulate:a", 1.0, 0.16)
	_note_tween.tween_property(pacenote_banner, "position:y", rest_y, 0.28) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_note_tween.tween_property(pacenote_banner, "scale", Vector2.ONE, 0.24) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_note_tween.tween_property(severity_box, "scale", Vector2.ONE, 0.34) \
		.set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)

	_note_tween.chain().tween_interval(2.2)
	_note_tween.chain().tween_property(pacenote_banner, "modulate:a", 0.0, 0.2)
	_note_tween.chain().tween_property(pacenote_banner, "position:y", rest_y - 26.0, 0.2) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)

	var banner_ref := pacenote_banner
	_note_tween.chain().tween_callback(func() -> void:
		if serial != _note_serial:
			return
		if is_instance_valid(banner_ref):
			banner_ref.visible = false
		_note_active = false
		_show_next_note())


func _add_hazard_tag(text: String) -> void:
	var chip := PanelContainer.new()
	chip.theme_type_variation = &"ChipRose"

	var label := Label.new()
	label.theme_type_variation = &"ChipLabelRose"
	label.text = text.to_upper()
	chip.add_child(label)
	hazard_row.add_child(chip)


func _severity_color(severity: int) -> Color:
	if severity <= 2:
		return ThemeManager.EMERALD
	if severity <= 4:
		return ThemeManager.AMBER
	return ThemeManager.ROSE


# ============================================================================
#  PAUSE / RESULTS OVERLAY
# ============================================================================

func _ensure_overlay() -> StageCompleteScreen:
	if _overlay != null and is_instance_valid(_overlay):
		return _overlay
	_overlay = COMPLETE_SCENE.instantiate() as StageCompleteScreen
	add_child(_overlay)
	_overlay.resume_requested.connect(_on_overlay_resume)
	_overlay.retry_requested.connect(_on_overlay_retry)
	_overlay.next_requested.connect(_on_overlay_next)
	_overlay.menu_requested.connect(_on_overlay_menu)
	return _overlay


func _open_pause() -> void:
	if _paused:
		return
	_paused = true
	pause_requested.emit()
	get_tree().paused = true
	_ensure_overlay().show_pause()


func _close_overlay() -> void:
	if _overlay != null and is_instance_valid(_overlay):
		_overlay.hide_screen()
	_paused = false
	get_tree().paused = false


func _on_overlay_resume() -> void:
	_close_overlay()


func _on_overlay_retry() -> void:
	_close_overlay()
	reset_stage()
	stage_restart_requested.emit()


func _on_overlay_next() -> void:
	_close_overlay()
	Rally.next_stage()
	var stage: Dictionary = Rally.get_stage()
	_stage_length_km = float(stage["length_km"])
	set_stage_info(stage["name"], Rally.selected_stage, Rally.get_stage_count())
	reset_stage()
	next_stage_requested.emit()


func _on_overlay_menu() -> void:
	get_tree().paused = false
	ThemeManager.go_to_scene(ThemeManager.SCENE_MAIN_MENU)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		if _paused:
			_on_overlay_resume()
		else:
			_open_pause()
