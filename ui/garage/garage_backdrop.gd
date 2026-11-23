extends Node3D
## Live 3D garage backdrop for the main menu.
##
## The menu Control tree is fully transparent on top of this node. The car sits
## on a turntable and the camera drifts with the mouse so the menu never feels
## static. Lights are animated with small amplitude sine offsets only — nothing
## that would distract from the navigation.

@export var turntable_speed := 0.10 ## radians / second
@export var parallax_strength := 0.30
@export var start_angle_deg := -26.0
@export var look_height := 0.95

@onready var turntable: Node3D = $Turntable
@onready var camera: Camera3D = $Camera3D
@onready var rim_teal: OmniLight3D = $RimTeal
@onready var rim_amber: OmniLight3D = $RimAmber
@onready var platform_ring: MeshInstance3D = $PlatformRing

var _elapsed := 0.0
var _camera_home := Vector3.ZERO
var _parallax := Vector2.ZERO
var _parallax_target := Vector2.ZERO
var _teal_energy := 4.2
var _amber_energy := 3.1


func _ready() -> void:
	_camera_home = camera.position
	turntable.rotation.y = deg_to_rad(start_angle_deg)


func _process(delta: float) -> void:
	_elapsed += delta

	# Slow turntable rotation.
	turntable.rotation.y += turntable_speed * delta

	# Breathing rim lights.
	rim_teal.light_energy = _teal_energy + sin(_elapsed * 0.8) * 0.35
	rim_amber.light_energy = _amber_energy + cos(_elapsed * 1.1) * 0.28

	# Platform ring idle pulse.
	if platform_ring != null:
		var pulse := 1.0 + sin(_elapsed * 1.4) * 0.02
		platform_ring.scale = Vector3(pulse, 1.0, pulse)

	# Mouse parallax (critically damped lerp).
	_parallax = _parallax.lerp(_parallax_target, 1.0 - exp(-delta * 3.5))
	camera.position = _camera_home + Vector3(_parallax.x, _parallax.y * 0.45, 0.0)
	camera.look_at(Vector3(0.0, look_height, 0.0), Vector3.UP)


func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var viewport_size := get_viewport().get_visible_rect().size
		if viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
			return
		var motion := event as InputEventMouseMotion
		_parallax_target = Vector2(
			(motion.position.x / viewport_size.x - 0.5) * -2.0,
			(motion.position.y / viewport_size.y - 0.5) * -2.0
		) * parallax_strength
	# Never consume input: menu buttons still need it.
