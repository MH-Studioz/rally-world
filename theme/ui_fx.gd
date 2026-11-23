class_name UIFX
extends RefCounted
## Small, allocation-free helpers shared by every Rally World screen.
##
## Focus feedback is animated by duplicating the theme's `focus` StyleBoxFlat
## once per control and tweening its teal left accent bar + glow. Because it is
## the *focus* box (drawn over the state box) the effect is visible for both
## keyboard and gamepad navigation without disturbing the mouse hover style.

const ACCENT_WIDTH := 6
const GLOW_MAX := 16


# --------------------------------------------------------------- focus ring ---

## Animates the teal left accent bar + glow of `button` when it gains/loses focus.
static func animate_focus(button: BaseButton, focused: bool, accent: Color = ThemeManager.TEAL) -> void:
	if not is_instance_valid(button):
		return

	var previous := _stored(button, "ui_focus_tween") as Tween
	if previous != null and previous.is_valid():
		previous.kill()

	# The focus box is built once per button and then animated. It is drawn over
	# the state box, so the accent bar + glow fade in for keyboard/gamepad focus
	# without touching the mouse hover style authored in the theme.
	var box := _stored(button, "ui_focus_box") as StyleBoxFlat
	if box == null:
		var themed := button.get_theme_stylebox("focus")
		if themed is StyleBoxFlat:
			box = themed.duplicate() as StyleBoxFlat
		else:
			box = StyleBoxFlat.new()
		box.set_meta("base_bg", box.bg_color)
		box.border_color = accent
		box.border_width_left = 0
		box.shadow_size = 0
		box.shadow_color = Color(accent, 0.0)
		var hidden := box.bg_color
		hidden.a = 0.0
		box.bg_color = hidden
		button.set_meta("ui_focus_box", box)
		button.add_theme_stylebox_override("focus", box)

	var base_bg := Color(ThemeManager.INDIGO, 1.0)
	if box.has_meta("base_bg"):
		base_bg = box.get_meta("base_bg")
	var from_p := clampf(float(box.border_width_left) / float(ACCENT_WIDTH), 0.0, 1.0)
	var target_p := 1.0 if focused else 0.0
	var accent_rgb := box.border_color

	var step := func(v: float) -> void:
		var p := lerpf(from_p, target_p, v)
		box.border_width_left = int(round(ACCENT_WIDTH * p))
		box.shadow_size = int(round(GLOW_MAX * p))
		var bg := base_bg
		bg.a = base_bg.a * p
		box.bg_color = bg
		box.shadow_color = Color(accent_rgb, 0.45 * p)
		box.border_color = Color(accent_rgb, lerpf(0.2, 1.0, p))

	var tw := button.create_tween()
	tw.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_method(step, 0.0, 1.0, 0.13)
	button.set_meta("ui_focus_tween", tw)


## Gently slides a child row to the right while its parent button is focused.
static func slide_row(row: Control, base_x: float, focused: bool, amount: float = 12.0, duration: float = 0.16) -> void:
	if not is_instance_valid(row):
		return
	var previous := _stored(row, "ui_slide_tween") as Tween
	if previous != null and previous.is_valid():
		previous.kill()
	var target := base_x + (amount if focused else 0.0)
	var tw := row.create_tween()
	tw.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(row, "position:x", target, duration)
	row.set_meta("ui_slide_tween", tw)


# ------------------------------------------------------------------ reveals ---

## Fades a Control in, optionally sliding it and/or delaying it.
static func reveal(node: Control, delay: float = 0.0, duration: float = 0.28,
		offset: Vector2 = Vector2.ZERO) -> void:
	if not is_instance_valid(node):
		return
	var start := node.modulate
	start.a = 0.0
	node.modulate = start
	var base_pos := node.position
	node.position = base_pos + offset

	var tw := node.create_tween()
	tw.set_parallel(true)
	tw.tween_property(node, "modulate:a", 1.0, duration).set_delay(delay) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	if offset != Vector2.ZERO:
		tw.tween_property(node, "position", base_pos, duration).set_delay(delay) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


## Quick pop used for badges and result medals.
static func pop(control: Control, from_scale: float = 0.82, duration: float = 0.34) -> void:
	if not is_instance_valid(control):
		return
	control.pivot_offset = control.size * 0.5
	control.scale = Vector2(from_scale, from_scale)
	var tw := control.create_tween()
	tw.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(control, "scale", Vector2.ONE, duration)


## Slight lift for a focused card.
static func lift(control: Control, focused: bool, amount: float = 0.022, duration: float = 0.16) -> void:
	if not is_instance_valid(control):
		return
	control.pivot_offset = control.size * 0.5
	var previous := _stored(control, "ui_lift_tween") as Tween
	if previous != null and previous.is_valid():
		previous.kill()
	var target := Vector2.ONE * (1.0 + (amount if focused else 0.0))
	var tw := control.create_tween()
	tw.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(control, "scale", target, duration)
	control.set_meta("ui_lift_tween", tw)


# ------------------------------------------------------------------ helpers ---

## get_meta() logs an engine error when the key is missing, so all optional
## tween handles go through this helper instead.
static func _stored(object: Object, key: String) -> Variant:
	return object.get_meta(key) if object.has_meta(key) else null

## All controls below `root` ignore the mouse (cards are built from children
## that must not steal clicks from their owning Button).
static func ignore_mouse_recursive(root: Node, except: Control = null) -> void:
	for child in root.get_children():
		if child is Control and child != except:
			child.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ignore_mouse_recursive(child, except)


static func clear_children(node: Node) -> void:
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()


## First visible, focusable control below `root` (used to focus drawers/modals).
static func first_focusable(root: Node) -> Control:
	for child in root.get_children():
		if child is Control and child.is_visible_in_tree() \
				and child.focus_mode != Control.FOCUS_NONE:
			return child
		var found := first_focusable(child)
		if found != null:
			return found
	return null
