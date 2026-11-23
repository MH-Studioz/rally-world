class_name StageProgress
extends Control
## Stage progress readout: track, sector ticks, finish line and a car marker
## that glides to the new position instead of snapping.

@export var track_thickness := 4.0
@export var marker_radius := 6.0
@export var track_color: Color = Color("#334155")
@export var fill_color: Color = Color("#14b8a6")
@export var marker_color: Color = Color("#f59e0b")

var progress := 0.0
var sector_splits := PackedFloat32Array([1.0 / 3.0, 2.0 / 3.0])

var _display := 0.0
var _glide: Tween


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)


func set_progress(ratio: float, immediate: bool = false) -> void:
	progress = clampf(ratio, 0.0, 1.0)
	if _glide != null and _glide.is_valid():
		_glide.kill()
	if immediate:
		_display = progress
		queue_redraw()
		return
	var step := func(v: float) -> void:
		_display = v
		queue_redraw()

	_glide = create_tween()
	_glide.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_glide.tween_method(step, _display, progress, 0.18)


func set_sector_splits(splits: PackedFloat32Array) -> void:
	sector_splits = splits
	queue_redraw()


func reset() -> void:
	if _glide != null and _glide.is_valid():
		_glide.kill()
	_display = 0.0
	progress = 0.0
	queue_redraw()


func _draw() -> void:
	var w := size.x
	var h := size.y
	if w < 12.0 or h < 8.0:
		return

	var y := h * 0.62
	var half := track_thickness * 0.5

	# Track bed.
	draw_rect(Rect2(0.0, y - half, w, track_thickness), Color(track_color, 0.55))

	# Completed distance.
	if _display > 0.001:
		draw_rect(Rect2(0.0, y - half, w * _display, track_thickness), fill_color)

	# Sector ticks (1px hairlines, matching the panel border).
	for split in sector_splits:
		var x := w * clampf(split, 0.0, 1.0)
		draw_line(Vector2(x, y - half - 5.0), Vector2(x, y + half + 5.0),
			Color(track_color, 0.95), 1.0)

	# Start / finish caps.
	draw_line(Vector2(0.5, y - half - 7.0), Vector2(0.5, y + half + 7.0),
		Color(track_color, 0.9), 2.0)
	draw_rect(Rect2(w - 2.0, y - half - 7.0, 2.0, track_thickness + 14.0), marker_color)

	# Car marker.
	var mx := clampf(w * _display, marker_radius, w - marker_radius)
	draw_circle(Vector2(mx, y), marker_radius * 2.1, Color(marker_color, 0.13))
	draw_circle(Vector2(mx, y), marker_radius * 1.35, Color(marker_color, 0.22))
	draw_colored_polygon(PackedVector2Array([
		Vector2(mx, y - 4.0),
		Vector2(mx - marker_radius, y - 4.0 - marker_radius * 1.5),
		Vector2(mx + marker_radius, y - 4.0 - marker_radius * 1.5),
	]), marker_color)
	draw_rect(Rect2(mx - 1.0, y - 4.0, 2.0, 8.0), marker_color)
