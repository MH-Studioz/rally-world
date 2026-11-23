@tool
class_name BiomeArt
extends Control
## Procedural, resolution-independent biome artwork for the stage cards.
##
## Everything is painted with `_draw()`: banded sky gradient, sun, three layers
## of seeded ridge silhouettes, weather (rain / dust / snow), a bottom scrim for
## label legibility and a subtle telemetry scanline overlay.

## 0 = Nordic pine forest, 1 = sun-baked canyon, 2 = alpine snow.
@export_enum("Pine Forest", "Canyon", "Alpine Snow") var biome := 0:
	set(value):
		biome = clampi(value, 0, 2)
		queue_redraw()

@export var show_scanlines := true:
	set(value):
		show_scanlines = value
		queue_redraw()

@export_range(0.0, 1.0, 0.05) var scrim_strength := 0.92:
	set(value):
		scrim_strength = value
		queue_redraw()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	resized.connect(queue_redraw)


func _draw() -> void:
	var w := size.x
	var h := size.y
	if w < 8.0 or h < 8.0:
		return

	var pal := _palette()
	var rng := RandomNumberGenerator.new()
	rng.seed = 7813 + biome * 977

	_draw_sky(w, h, pal)
	_draw_sun(w, h, pal)

	match biome:
		0:
			_draw_forest(w, h, pal, rng)
		1:
			_draw_canyon(w, h, pal, rng)
		2:
			_draw_alpine(w, h, pal, rng)

	_draw_weather(w, h, pal, rng)
	_draw_scrim(w, h)
	if show_scanlines:
		_draw_scanlines(w, h)


# ------------------------------------------------------------------ palettes ---

func _palette() -> Dictionary:
	match biome:
		0:
			return {
				"sky_top": Color("#07161d"),
				"sky_bottom": Color("#20403f"),
				"sun": Color("#f59e0b"),
				"sun_glow": Color("#fbbf24"),
				"ridge_far": Color("#14303a"),
				"ridge_mid": Color("#0d2730"),
				"ridge_near": Color("#081b22"),
				"foreground": Color("#040f13"),
				"accent": Color("#14b8a6"),
			}
		1:
			return {
				"sky_top": Color("#1c0f1e"),
				"sky_bottom": Color("#7a3418"),
				"sun": Color("#fbbf24"),
				"sun_glow": Color("#f59e0b"),
				"ridge_far": Color("#4a2216"),
				"ridge_mid": Color("#33160f"),
				"ridge_near": Color("#210d09"),
				"foreground": Color("#150705"),
				"accent": Color("#f59e0b"),
			}
		_:
			return {
				"sky_top": Color("#0b1a33"),
				"sky_bottom": Color("#3b5f7d"),
				"sun": Color("#e2f2ff"),
				"sun_glow": Color("#a5c9e8"),
				"ridge_far": Color("#4c6b85"),
				"ridge_mid": Color("#33556e"),
				"ridge_near": Color("#1d3548"),
				"foreground": Color("#0c1a26"),
				"accent": Color("#a5f3fc"),
			}


# --------------------------------------------------------------------- sky ----

func _draw_sky(w: float, h: float, pal: Dictionary) -> void:
	var bands := 32
	var band_h := h / float(bands)
	for i in bands:
		var t := float(i) / float(bands - 1)
		var color: Color = (pal["sky_top"] as Color).lerp(pal["sky_bottom"] as Color, t)
		draw_rect(Rect2(0.0, band_h * float(i), w, band_h + 1.0), color)


func _draw_sun(w: float, h: float, pal: Dictionary) -> void:
	var pos := Vector2(w * 0.76, h * 0.33)
	var radius := minf(w, h) * 0.115
	var glow: Color = pal["sun_glow"]

	draw_circle(pos, radius * 2.5, Color(glow, 0.045))
	draw_circle(pos, radius * 1.75, Color(glow, 0.08))
	draw_circle(pos, radius * 1.25, Color(glow, 0.13))
	draw_circle(pos, radius, pal["sun"])

	# Horizon haze band across the sun keeps the illustration painterly.
	draw_rect(Rect2(0.0, h * 0.41, w, h * 0.02), Color(pal["sky_bottom"], 0.35))


# ----------------------------------------------------------------- ridges -----

## Fills a jagged ridge with a vertical gradient using convex quads.
func _fill_ridge(w: float, h: float, heights: PackedFloat32Array,
		top: Color, bottom: Color) -> void:
	var segments := heights.size() - 1
	if segments <= 0:
		return
	var step := w / float(segments)
	for i in segments:
		var x0 := step * float(i)
		var x1 := step * float(i + 1)
		var y0 := heights[i]
		var y1 := heights[i + 1]
		var quad := PackedVector2Array([
			Vector2(x0, y0),
			Vector2(x1, y1),
			Vector2(x1, h + 6.0),
			Vector2(x0, h + 6.0),
		])
		draw_polygon(quad, PackedColorArray([top, top, bottom, bottom]))


func _ridge_heights(w: float, base_y: float, amplitude: float,
		segments: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var heights := PackedFloat32Array()
	var phase := rng.randf_range(0.0, TAU)
	for i in segments + 1:
		var t := float(i) / float(segments)
		var wave := absf(sin(t * 6.3 + phase)) * 0.55
		var jitter := rng.randf_range(0.45, 1.0) * 0.45
		heights.append(base_y - amplitude * (wave + jitter))
	return heights


func _draw_forest(w: float, h: float, pal: Dictionary, rng: RandomNumberGenerator) -> void:
	var far := _ridge_heights(w, h * 0.62, h * 0.20, 22, rng)
	_fill_ridge(w, h, far, pal["ridge_far"], pal["ridge_mid"])

	var mid := _ridge_heights(w, h * 0.76, h * 0.16, 18, rng)
	_fill_ridge(w, h, mid, pal["ridge_mid"], pal["ridge_near"])

	# Dense pine line along the lower third.
	var base := h * 0.90
	for i in 46:
		var x := (w / 45.0) * float(i) + rng.randf_range(-6.0, 6.0)
		var tree_w := rng.randf_range(w * 0.022, w * 0.042)
		var tree_h := rng.randf_range(h * 0.10, h * 0.22)
		var tint: Color = (pal["foreground"] as Color).lerp(pal["ridge_near"] as Color, rng.randf_range(0.0, 0.4))
		draw_colored_polygon(PackedVector2Array([
			Vector2(x, base),
			Vector2(x + tree_w * 0.5, base - tree_h),
			Vector2(x + tree_w, base),
		]), tint)
	draw_rect(Rect2(0.0, base - 2.0, w, h - base + 4.0), pal["foreground"])


func _draw_canyon(w: float, h: float, pal: Dictionary, rng: RandomNumberGenerator) -> void:
	var far := _ridge_heights(w, h * 0.58, h * 0.16, 16, rng)
	_fill_ridge(w, h, far, pal["ridge_far"], pal["ridge_mid"])

	var mid := _ridge_heights(w, h * 0.72, h * 0.12, 14, rng)
	_fill_ridge(w, h, mid, pal["ridge_mid"], pal["ridge_near"])

	# Layered mesas: flat-topped trapezoids.
	var layers := [
		{"y": 0.66, "color": pal["ridge_near"], "heights": [0.18, 0.10, 0.16, 0.26]},
		{"y": 0.82, "color": pal["foreground"], "heights": [0.12, 0.22, 0.08, 0.18]},
	]
	for layer in layers:
		var base: float = h * float(layer["y"])
		var color: Color = layer["color"]
		var widths := [0.18, 0.24, 0.16, 0.28]
		var x := -w * 0.05
		for i in widths.size():
			var mw: float = w * float(widths[i]) + rng.randf_range(-w * 0.02, w * 0.02)
			var mh: float = h * float(layer["heights"][i])
			draw_colored_polygon(PackedVector2Array([
				Vector2(x, base),
				Vector2(x + mw * 0.16, base - mh),
				Vector2(x + mw * 0.84, base - mh),
				Vector2(x + mw, base),
			]), color)
			# Faint sunlit top edge.
			draw_line(Vector2(x + mw * 0.16, base - mh), Vector2(x + mw * 0.84, base - mh),
				Color(pal["accent"], 0.18), 1.0)
			x += mw * 0.92
	draw_rect(Rect2(0.0, h * 0.93, w, h * 0.07 + 4.0), pal["foreground"])


func _draw_alpine(w: float, h: float, pal: Dictionary, rng: RandomNumberGenerator) -> void:
	var far := _ridge_heights(w, h * 0.55, h * 0.26, 12, rng)
	_fill_ridge(w, h, far, pal["ridge_far"], pal["ridge_mid"])

	# Snow caps on the far peaks.
	for i in range(1, far.size() - 1, 2):
		var peak := Vector2((w / float(far.size() - 1)) * float(i), far[i])
		if peak.y < h * 0.52:
			draw_colored_polygon(PackedVector2Array([
				peak,
				peak + Vector2(-w * 0.035, h * 0.10),
				peak + Vector2(w * 0.035, h * 0.10),
			]), Color("#e8f4ff"))

	var mid := _ridge_heights(w, h * 0.74, h * 0.20, 10, rng)
	_fill_ridge(w, h, mid, pal["ridge_mid"], pal["ridge_near"])

	# Foreground snow drift.
	var drift := PackedVector2Array()
	drift.append(Vector2(0.0, h))
	drift.append(Vector2(0.0, h * 0.90))
	for i in 13:
		var x := w / 12.0 * float(i)
		var y := h * 0.90 - absf(sin(float(i) * 0.9)) * h * 0.05
		drift.append(Vector2(x, y))
	drift.append(Vector2(w, h * 0.90))
	drift.append(Vector2(w, h))
	draw_colored_polygon(drift, pal["foreground"])


# ---------------------------------------------------------------- weather -----

func _draw_weather(w: float, h: float, pal: Dictionary, rng: RandomNumberGenerator) -> void:
	match biome:
		0:
			# Rain: short diagonal streaks.
			for i in 70:
				var x := rng.randf_range(0.0, w)
				var y := rng.randf_range(0.0, h * 0.96)
				var length := rng.randf_range(h * 0.03, h * 0.09)
				draw_line(Vector2(x, y), Vector2(x - length * 0.28, y + length),
					Color(0.75, 0.9, 1.0, rng.randf_range(0.05, 0.18)), 1.0)
		1:
			# Dust haze: horizontal bands.
			for i in 9:
				var y := rng.randf_range(h * 0.35, h * 0.95)
				draw_rect(Rect2(0.0, y, w, rng.randf_range(1.0, 3.0)),
					Color(pal["accent"], rng.randf_range(0.03, 0.09)))
		2:
			# Snow: soft flakes.
			for i in 80:
				var p := Vector2(rng.randf_range(0.0, w), rng.randf_range(0.0, h * 0.95))
				draw_circle(p, rng.randf_range(0.6, 1.9),
					Color(1.0, 1.0, 1.0, rng.randf_range(0.12, 0.4)))


# ----------------------------------------------------------------- overlays ---

func _draw_scrim(w: float, h: float) -> void:
	var bands := 18
	var start := h * 0.42
	var band_h := (h - start) / float(bands)
	for i in bands:
		var t := float(i) / float(bands - 1)
		var alpha := pow(t, 1.8) * scrim_strength
		draw_rect(Rect2(0.0, start + band_h * float(i), w, band_h + 1.0),
			Color(0.02, 0.04, 0.07, alpha))


func _draw_scanlines(w: float, h: float) -> void:
	var y := 2.0
	while y < h:
		draw_line(Vector2(0.0, y), Vector2(w, y), Color(0.0, 0.0, 0.0, 0.07), 1.0)
		y += 4.0
