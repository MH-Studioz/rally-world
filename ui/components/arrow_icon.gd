@tool
class_name ArrowIcon
extends Control
## Procedural rally direction arrow. Drawn as a single filled polygon so it is
## resolution independent (no icon texture, no filtering artefacts).

## 0 = right, 1 = left, 2 = up, 3 = down.
@export_enum("Right", "Left", "Up", "Down") var facing := 0:
	set(value):
		facing = clampi(value, 0, 3)
		queue_redraw()

@export var tint: Color = Color("#94a3b8"):
	set(value):
		tint = value
		queue_redraw()

@export_range(0.4, 1.0, 0.02) var fill_ratio := 0.92:
	set(value):
		fill_ratio = value
		queue_redraw()

const ARROW := [
	Vector2(-0.92, -0.20),
	Vector2(0.06, -0.20),
	Vector2(0.06, -0.62),
	Vector2(0.96, 0.00),
	Vector2(0.06, 0.62),
	Vector2(0.06, 0.20),
	Vector2(-0.92, 0.20),
]


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)


## Direction from a pacenote: -1 left, 0 straight, 1 right.
func set_direction(direction: int) -> void:
	match direction:
		-1:
			facing = 1
		0:
			facing = 2
		1:
			facing = 0
	queue_redraw()


func set_tint(color: Color) -> void:
	tint = color


func _draw() -> void:
	var extent := minf(size.x, size.y)
	if extent <= 2.0:
		return

	var angle := 0.0
	match facing:
		1:
			angle = PI
		2:
			angle = -PI * 0.5
		3:
			angle = PI * 0.5

	var half := extent * 0.5 * fill_ratio
	var origin := size * 0.5
	var points := PackedVector2Array()
	for raw in ARROW:
		var p: Vector2 = raw
		points.append(origin + (p * half).rotated(angle))

	# Soft under-glow makes the arrow readable over any track surface.
	var glow := PackedVector2Array()
	for p in points:
		glow.append(origin + (p - origin) * 1.22)
	draw_colored_polygon(glow, Color(tint, 0.14))
	draw_colored_polygon(points, tint)
