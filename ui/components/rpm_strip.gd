class_name RpmStrip
extends Control
## Segmented rev counter. Teal below 82% of max RPM, amber up to the redline,
## rose beyond it. Above `redline_rpm` the whole strip strobes.
##
## Drawn per-segment (rather than a bitmap TextureProgressBar) so the strip is
## pixel-crisp at any resolution and the segment count can be tuned per car.

@export var max_rpm := 8000.0
@export var redline_rpm := 6800.0
@export var segment_count := 34
@export var segment_gap := 2.0
@export var amber_ratio := 0.82

@export var lit_low: Color = Color("#14b8a6")
@export var lit_mid: Color = Color("#f59e0b")
@export var lit_high: Color = Color("#ef4444")
@export var unlit: Color = Color("#334155")

var _rpm := 0.0
var _flash_time := 0.0
var _flashing := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)
	set_process(false)


func set_rpm(rpm: float) -> void:
	_rpm = clampf(rpm, 0.0, max_rpm)
	var should_flash := _rpm >= redline_rpm
	if should_flash != _flashing:
		_flashing = should_flash
		set_process(_flashing)
		if not _flashing:
			_flash_time = 0.0
	queue_redraw()


func get_rpm() -> float:
	return _rpm


func is_redlining() -> bool:
	return _rpm >= redline_rpm


func _process(delta: float) -> void:
	_flash_time += delta
	queue_redraw()


func _draw() -> void:
	var w := size.x
	var h := size.y
	if w < 8.0 or h < 4.0:
		return

	var count := maxi(segment_count, 4)
	var gap := minf(segment_gap, w / float(count) * 0.6)
	var seg_w := (w - gap * float(count - 1)) / float(count)
	if seg_w <= 0.5:
		return

	var redline_ratio := clampf(redline_rpm / max_rpm, 0.0, 1.0)
	var flash := 1.0
	if _flashing:
		flash = 0.55 + 0.45 * absf(sin(_flash_time * 11.0))

	for i in count:
		var x := float(i) * (seg_w + gap)
		var threshold := float(i + 1) / float(count)
		var is_lit := threshold <= (_rpm / max_rpm) + 0.0001

		var color: Color
		if threshold > redline_ratio:
			color = lit_high
		elif threshold > amber_ratio:
			color = lit_mid
		else:
			color = lit_low

		var rect := Rect2(x, 0.0, seg_w, h)
		if is_lit:
			var lit := color
			if threshold > redline_ratio:
				lit.a = flash
			draw_rect(rect, lit)
			# Glow only on the top 1/3 to keep it readable at small sizes.
			draw_rect(Rect2(x, 0.0, seg_w, maxf(2.0, h * 0.34)), Color(lit, lit.a * 0.35))
		else:
			draw_rect(rect, Color(unlit, 0.45))

	# Redline marker notch.
	var rx := w * redline_ratio
	draw_line(Vector2(rx, -3.0), Vector2(rx, h + 3.0), Color(lit_high, 0.75), 1.0)
