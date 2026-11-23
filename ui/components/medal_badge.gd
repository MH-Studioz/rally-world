@tool
class_name MedalBadge
extends Control
## Procedural medal: ribbon, brushed-metal disc, tick ring and rally bolt.
## Colours follow the telemetry palette (gold / silver / bronze / none).

## 0 = gold, 1 = silver, 2 = bronze, 3 = none.
@export_enum("Gold", "Silver", "Bronze", "None") var medal := 0:
	set(value):
		medal = clampi(value, 0, 3)
		queue_redraw()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)


func set_medal(medal_name: String) -> void:
	match medal_name:
		"gold":
			medal = 0
		"silver":
			medal = 1
		"bronze":
			medal = 2
		_:
			medal = 3
	queue_redraw()


func _metal() -> Dictionary:
	match medal:
		0:
			return {"light": Color("#ffe08a"), "base": Color("#f5c451"), "dark": Color("#8a5a12"), "ink": Color("#3b2a08")}
		1:
			return {"light": Color("#f2f7ff"), "base": Color("#c7d2de"), "dark": Color("#5d6b7d"), "ink": Color("#1f2a36")}
		2:
			return {"light": Color("#f0b183"), "base": Color("#c97c4a"), "dark": Color("#6d3a1c"), "ink": Color("#2a1409")}
		_:
			return {"light": Color("#475569"), "base": Color("#334155"), "dark": Color("#1e293b"), "ink": Color("#0f172a")}


func _draw() -> void:
	var extent := minf(size.x, size.y)
	if extent < 16.0:
		return

	var metal := _metal()
	var center := Vector2(size.x * 0.5, size.y * 0.57)
	var radius := extent * 0.31

	# Ribbon: two tapered bands behind the disc.
	var ribbon := metal["dark"] as Color
	var left_band := PackedVector2Array([
		Vector2(center.x - radius * 0.62, 0.0),
		Vector2(center.x - radius * 0.16, 0.0),
		Vector2(center.x + radius * 0.18, center.y - radius * 0.2),
		Vector2(center.x - radius * 0.18, center.y - radius * 0.2),
	])
	var right_band := PackedVector2Array([
		Vector2(center.x + radius * 0.16, 0.0),
		Vector2(center.x + radius * 0.62, 0.0),
		Vector2(center.x + radius * 0.18, center.y - radius * 0.2),
		Vector2(center.x - radius * 0.18, center.y - radius * 0.2),
	])
	draw_colored_polygon(left_band, ribbon)
	draw_colored_polygon(right_band, Color(ribbon, 0.75))

	# Disc halo + brushed metal (concentric lerp fakes a radial gradient).
	draw_circle(center, radius * 1.38, Color(metal["base"], 0.07))
	draw_circle(center, radius * 1.16, Color(metal["base"], 0.12))
	var steps := 16
	for i in steps:
		var t := float(i) / float(steps - 1)
		var c: Color = (metal["dark"] as Color).lerp(metal["light"] as Color, pow(1.0 - t, 0.8))
		draw_circle(center, radius * (1.0 - t * 0.72), c)

	# Rim.
	draw_arc(center, radius, 0.0, TAU, 72, metal["light"] as Color, maxf(1.5, radius * 0.045), true)
	draw_arc(center, radius * 0.74, 0.0, TAU, 64, Color(metal["ink"], 0.35), maxf(1.0, radius * 0.02), true)

	# Tick ring.
	for i in 24:
		var angle := TAU * float(i) / 24.0
		var inner := center + Vector2(cos(angle), sin(angle)) * radius * 1.04
		var outer := center + Vector2(cos(angle), sin(angle)) * radius * 1.13
		draw_line(inner, outer, Color(metal["light"], 0.35), 1.0)

	_draw_bolt(center, radius * 0.52, metal["ink"] as Color)

	# "No medal" cross-out.
	if medal == 3:
		var r := radius * 0.9
		draw_line(center + Vector2(-r, -r), center + Vector2(r, r), Color("#ef4444", 0.7), maxf(2.0, radius * 0.06), true)
		draw_line(center + Vector2(r, -r), center + Vector2(-r, r), Color("#ef4444", 0.7), maxf(2.0, radius * 0.06), true)


func _draw_bolt(center: Vector2, r: float, ink: Color) -> void:
	var bolt := PackedVector2Array([
		Vector2(0.18, -1.0),
		Vector2(-0.52, 0.10),
		Vector2(-0.06, 0.10),
		Vector2(-0.20, 1.0),
		Vector2(0.54, -0.14),
		Vector2(0.06, -0.14),
	])
	var points := PackedVector2Array()
	for p in bolt:
		points.append(center + p * r)
	draw_colored_polygon(points, ink)
