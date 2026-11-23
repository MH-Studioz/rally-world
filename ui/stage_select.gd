extends Control
## RALLY WORLD — stage & biome selector.
##
## One authored card is cloned per extra rally and every card is populated from
## the single source of truth in `Rally.STAGES`, so the menu, HUD and results
## screen always agree on times and surfaces. Six cards do not fit at once, so
## the row scrolls sideways and follows keyboard focus.
##
## Navigation: ← → moves between cards, ↓ jumps to START STAGE, ESC returns.

const CARD_NAMES := ["CardNordic", "CardCanyon", "CardAlpine"]
const MEDAL_ORDER := ["gold", "silver", "bronze"]

@onready var card_row: HBoxContainer = %CardRow
@onready var back_button: Button = %BackButton
@onready var start_button: Button = %StartButton
@onready var selection_info: Label = %SelectionInfo
@onready var selection_best: Label = %SelectionBest

var _cards: Array[Button] = []
var _selected := 0


func _ready() -> void:
	_wrap_row_in_scroll()
	_collect_cards()
	back_button.pressed.connect(_go_back)
	start_button.pressed.connect(_start_selected)

	for i in _cards.size():
		var card := _cards[i]
		_apply_stage(card, Rally.STAGES[i])
		_build_medal_rows(card, Rally.STAGES[i])
		card.pressed.connect(_start_selected)
		card.focus_entered.connect(_on_card_focus.bind(i))
		card.mouse_entered.connect(_on_card_hover.bind(i))
		UIFX.ignore_mouse_recursive(card)

	_wire_focus()
	_selected = clampi(Rally.selected_stage, 0, _cards.size() - 1)
	_refresh_selection()
	_animate_intro()
	_cards[_selected].grab_focus()


## Six rallies no longer fit on one screen, so the card row scrolls sideways
## and follows keyboard focus.
func _wrap_row_in_scroll() -> void:
	var parent := card_row.get_parent()
	var index := card_row.get_index()
	parent.remove_child(card_row)
	var scroll := ScrollContainer.new()
	scroll.name = "CardScroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(scroll)
	parent.move_child(scroll, index)
	scroll.add_child(card_row)
	card_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL


## Clones the authored card for every stage past the first three.
func _collect_cards() -> void:
	var template := card_row.get_node_or_null(CARD_NAMES[0]) as Button
	for i in range(CARD_NAMES.size(), Rally.get_stage_count()):
		if template == null:
			break
		var copy := template.duplicate() as Button
		copy.name = "CardExtra%d" % i
		for node in copy.find_children("*", "", true, false):
			node.unique_name_in_owner = false
		card_row.add_child(copy)

	_cards.clear()
	for child in card_row.get_children():
		if child is Button:
			_cards.append(child)


# ============================================================================
#  DATA BINDING
# ============================================================================

func _apply_stage(card: Button, stage: Dictionary) -> void:
	var art := card.find_child("Art", true, false) as BiomeArt
	if art != null:
		art.biome = int(stage["biome"])

	_text(card, "BiomeKicker", stage["biome_name"])
	_text(card, "StageName", stage["name"])
	_text(card, "Region", stage["region"])
	_text(card, "SurfaceLabel", stage["surface"])
	_text(card, "WeatherLabel", stage["weather"])
	_text(card, "LengthValue", "%.1f KM" % float(stage["length_km"]))
	_text(card, "GripValue", "%d%%" % roundi(float(stage["grip"]) * 100.0))

	var grip_bar := card.find_child("GripBar", true, false) as ProgressBar
	if grip_bar != null:
		grip_bar.value = float(stage["grip"]) * 100.0

	card.tooltip_text = "%s — %.1f km, %s" % [stage["name"], stage["length_km"], stage["surface"]]


func _build_medal_rows(card: Button, stage: Dictionary) -> void:
	var list := card.find_child("MedalList", true, false) as VBoxContainer
	if list == null:
		return
	UIFX.clear_children(list)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)

	var target_label := Label.new()
	target_label.theme_type_variation = &"Kicker"
	target_label.text = "TARGET TIMES"
	target_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var medal_label := Label.new()
	medal_label.theme_type_variation = &"Micro"
	medal_label.text = "MEDAL"

	header.add_child(target_label)
	header.add_child(medal_label)
	list.add_child(header)

	for medal in MEDAL_ORDER:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		row.custom_minimum_size = Vector2(0, 22)

		var dot := ColorRect.new()
		dot.color = Rally.medal_color(medal)
		dot.custom_minimum_size = Vector2(8, 8)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER

		var name_label := Label.new()
		name_label.theme_type_variation = &"ChipLabel"
		name_label.text = medal.to_upper()
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL

		var time_label := Label.new()
		time_label.theme_type_variation = &"Mono"
		time_label.text = Rally.format_time(stage[medal])
		time_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER

		row.add_child(dot)
		row.add_child(name_label)
		row.add_child(time_label)
		list.add_child(row)


func _text(card: Button, node_name: String, value: Variant) -> void:
	var label := card.find_child(node_name, true, false) as Label
	if label != null:
		label.text = str(value)


# ============================================================================
#  FOCUS / SELECTION
# ============================================================================

func _wire_focus() -> void:
	var count := _cards.size()
	for i in count:
		var card := _cards[i]
		card.focus_neighbor_left = card.get_path_to(_cards[posmod(i - 1, count)])
		card.focus_neighbor_right = card.get_path_to(_cards[posmod(i + 1, count)])
		card.focus_neighbor_bottom = card.get_path_to(start_button)
		card.focus_neighbor_top = card.get_path_to(card)

	start_button.focus_neighbor_top = start_button.get_path_to(_cards[0])
	back_button.focus_neighbor_bottom = back_button.get_path_to(_cards[0])


func _on_card_focus(index: int) -> void:
	_selected = index
	Rally.select_stage(index)
	_refresh_selection()

	for i in _cards.size():
		var card := _cards[i]
		var focused := i == index
		UIFX.lift(card, focused)
		card.z_index = 2 if focused else 0

	start_button.focus_neighbor_top = start_button.get_path_to(_cards[index])


func _on_card_hover(index: int) -> void:
	_cards[index].grab_focus()


func _refresh_selection() -> void:
	var stage: Dictionary = Rally.STAGES[_selected]
	selection_info.text = "%s  ·  %.1f KM  ·  %s" % [
		stage["name"], stage["length_km"], stage["surface"]
	]
	var pb := Rally.get_personal_best(stage["id"])
	var medal := Rally.medal_for(stage, pb)
	selection_best.text = "PERSONAL BEST  %s  ·  %s" % [
		Rally.format_time(pb), medal.to_upper() if medal != "none" else "NO MEDAL"
	]
	selection_best.add_theme_color_override("font_color", Rally.medal_color(medal))

	# Small confirmation pulse on the selected rally readout.
	selection_info.pivot_offset = selection_info.size * 0.5
	var tw := create_tween()
	tw.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(selection_info, "scale", Vector2.ONE, 0.18).from(Vector2(0.985, 0.985))


func _start_selected() -> void:
	if ThemeManager.is_transitioning():
		return
	Rally.select_stage(_selected)
	ThemeManager.go_to_scene(ThemeManager.SCENE_STAGE)


func _go_back() -> void:
	if ThemeManager.is_transitioning():
		return
	ThemeManager.go_to_scene(ThemeManager.SCENE_MAIN_MENU)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_go_back()


# ============================================================================
#  INTRO
# ============================================================================

func _animate_intro() -> void:
	for i in _cards.size():
		var card := _cards[i]
		card.modulate.a = 0.0
		var tw := card.create_tween()
		tw.tween_interval(0.05 + i * 0.07)
		tw.tween_property(card, "modulate:a", 1.0, 0.3).set_trans(Tween.TRANS_SINE)

	selection_info.modulate.a = 0.0
	var info_tw := create_tween()
	info_tw.tween_interval(0.26)
	info_tw.tween_property(selection_info, "modulate:a", 1.0, 0.28)
