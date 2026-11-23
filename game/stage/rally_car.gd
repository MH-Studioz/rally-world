class_name RallyCar
extends RigidBody3D
## Rally car — rigid body with four raycast suspension corners.
##
## The chassis is a real RigidBody3D, so weight transfer, crest jumps, landings
## and rolls come out of the simulation rather than being faked. Everything the
## player feels is a tyre force computed per corner: spring/damper suspension,
## a friction-circle lateral model, AWD/RWD drive, ABS and traction control.
##
## Every tuning value is exported and grouped, so the Inspector is the tuning
## shop. The drivetrain, power and top speed are seeded from the selected car's
## specification in `Rally.CARS`.
##
##   car.place_at(point, forward)   # teleport (start line / respawn)
##   car.speed_kmh · car.gear · car.rpm · car.hud_gear() · car.grounded

signal landed(impact_speed: float)
signal telemetry_updated(speed_kmh: float, gear: int, rpm: float, damage_pct: float)

@export_group("Engine & Speed")
@export var engine_power := 18000.0        ## Newtons at the wheels, all driven wheels combined.
@export var reverse_power := 9000.0
@export var max_speed_kmh := 185.0
@export var braking_force := 14200.0
@export var drag_coefficient := 0.36       ## Quadratic aero drag.
@export var downforce := 2200.0            ## Newtons at top speed.
@export_range(0.0, 1.0) var drive_split_front := 0.5
@export var rpm_idle := 950.0
@export var rpm_limit := 7600.0

@export_group("Steering & Rally Drift")
@export var max_steer_angle := 30.0
## Key travel: how fast a held steering key reaches full lock (per second).
@export var steer_rate := 3.4
@export var steer_return_rate := 5.4
## Speed-sensitive lock: the front tyres are never asked for more cornering
## than they can give, which is what stops a keyboard car from ploughing.
@export var grip_limited_steer := true
@export var cornering_g := 1.15
@export_range(0.0, 1.0) var base_lateral_grip := 0.88
@export_range(0.0, 1.0) var handbrake_grip := 0.25
@export var drift_assist_torque := 5200.0
## Resists yaw the player did not ask for. Kept low: it is a stability aid, not
## a hand of god — at 2600 the car refused to rotate on the handbrake.
@export var yaw_damping := 950.0
@export var throttle_rate := 7.0            ## How fast the throttle key ramps in.
@export var brake_rate := 9.0
@export var coast_rate := 7.0

@export_group("Suspension")
@export var suspension_rest_dist := 0.64
@export var spring_strength := 38000.0
@export var spring_damper := 4200.0
@export var wheel_radius := 0.39
@export var wheel_base := 2.58
@export var track_width := 1.72
@export var anti_roll_stiffness := 900.0
@export var max_suspension_force := 62000.0

@export_group("Damage & Rewind")
## Wear added per m/s over the threshold. 0.006 means a 30 m/s crash costs
## about 6% of the car, so an event is not over after a couple of taps.
@export var damage_sensitivity := 0.006
## Below this closing speed nothing bends: gravel strikes and kerb scrapes are
## free, and only a real crash counts. 12 m/s ≈ 43 km/h.
@export var impact_threshold := 12.0
## No single contact can take more than this share of a full rebuild.
@export var max_impact_damage := 0.06
## Vertical speed at touchdown that starts costing suspension.
@export var landing_damage_threshold := 10.0
@export var allow_rewind := true
@export var rewind_seconds := 5.0

@export_group("Assists")
## 0 = raw simulation, 1 = maximum help. Runtime values live in Rally.assists so
## the pause menu can change them mid-run.
@export_range(0.0, 1.0) var counter_steer_assist := 0.55
@export_range(0.0, 1.0) var traction_control := 0.45
@export_range(0.0, 1.0) var abs_assist := 0.55

@export_group("Visuals")
@export var dust_enabled := true
@export var exhaust_pops := true
@export var grime_per_km := 0.55           ## Mud build-up on the paint per kilometre.

@export_group("State")
@export var drive_enabled := true
## Hold pins the car on the start line during the countdown.
var hold := false

## Speed at which each gear is done; gear selection is a direct lookup, so a
## shift costs nothing but the next frame (no shift timer, no rpm hang).
const GEAR_TOP_KMH := [0.0, 46.0, 84.0, 122.0, 160.0, 198.0, 260.0]
const REWIND_HZ := 60.0

var speed_kmh := 0.0
var gear := 1
var rpm := 950.0
var throttle_input := 0.0
var steer_input := 0.0
var grounded := 0
var airtime := 0.0
var slip := 0.0                            ## 0..1 lateral slide, used by dust + audio hooks.

var _heading := 0.0
var _steer := 0.0
var _along := 0.0
var _wheel_spin := 0.0
var _gear_timer := 0.0
var _flip_timer := 0.0
var _airborne_peak := 0.0
var _was_airborne := false
var _grime := 0.0
var engine_wear := 0.0
var suspension_wear := 0.0
var _alignment := 0.0
var _rewind: Array[Dictionary] = []
var _rewind_accum := 0.0

var _rays: Array[RayCast3D] = []
var _wheels: Array[Node3D] = []
var _dust: Array[GPUParticles3D] = []
var _flame: GPUParticles3D
var _rear_light: OmniLight3D

@onready var model: RallyCarModel = get_node_or_null("Model") as RallyCarModel


func _ready() -> void:
	mass = 1090.0
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0.0, 0.42, 0.02)
	continuous_cd = true
	can_sleep = false
	angular_damp = 1.4
	linear_damp = 0.05
	contact_monitor = true
	max_contacts_reported = 6
	body_entered.connect(_on_body_entered)

	var chassis := PhysicsMaterial.new()
	chassis.friction = 0.05          # Only the tyres grip; the shell must slide.
	chassis.bounce = 0.02
	physics_material_override = chassis

	_seed_from_car_data()
	_setup_input()
	_setup_corners()
	_setup_effects()
	_heading = rotation.y
	_sync_assists()


func _seed_from_car_data() -> void:
	if not Rally.CARS.is_empty():
		var car: Dictionary = Rally.CAR
		max_speed_kmh = float(car["top_speed_kmh"]) * 0.94
		engine_power = float(car["power_hp"]) * 58.0
		braking_force = float(car["weight_kg"]) * 13.0
		mass = float(car["weight_kg"])
		var rwd := str(car["drivetrain"]) == "RWD"
		drive_split_front = 0.0 if rwd else 0.5
		base_lateral_grip = 0.84 if rwd else 0.88
		drift_assist_torque = 6200.0 if rwd else 5200.0
	# Damage carried over from the previous stage, repaired in the service park.
	apply_wear(Rally.stage_damage * 0.01)


## Action map is registered at runtime so the stage works in any project.
func _setup_input() -> void:
	_add_keys(&"rally_accelerate", [KEY_W, KEY_UP], JOY_AXIS_TRIGGER_RIGHT, 1.0)
	_add_keys(&"rally_brake", [KEY_S, KEY_DOWN], JOY_AXIS_TRIGGER_LEFT, 1.0)
	_add_keys(&"rally_left", [KEY_A, KEY_LEFT], JOY_AXIS_LEFT_X, -1.0)
	_add_keys(&"rally_right", [KEY_D, KEY_RIGHT], JOY_AXIS_LEFT_X, 1.0)
	_add_keys(&"rally_handbrake", [KEY_SPACE], -1, 1.0, JOY_BUTTON_B)
	_add_keys(&"rally_rewind", [KEY_BACKSPACE, KEY_Z], -1, 1.0)


func _add_keys(action: StringName, keys: Array, joy_axis: int, joy_direction: float,
		joy_button: int = -1) -> void:
	if InputMap.has_action(action):
		return
	InputMap.add_action(action, 0.18)
	for key in keys:
		# Bind both the physical position and the printed key, so WASD works on
		# QWERTY, AZERTY and anything else without the player rebinding.
		var physical := InputEventKey.new()
		physical.physical_keycode = key
		InputMap.action_add_event(action, physical)
		var layout := InputEventKey.new()
		layout.keycode = key
		InputMap.action_add_event(action, layout)
	if joy_axis >= 0:
		var axis_event := InputEventJoypadMotion.new()
		axis_event.axis = joy_axis
		axis_event.axis_value = joy_direction
		InputMap.action_add_event(action, axis_event)
	if joy_button >= 0:
		var button_event := InputEventJoypadButton.new()
		button_event.button_index = joy_button
		InputMap.action_add_event(action, button_event)


# ------------------------------------------------------------------ corners ---

func _setup_corners() -> void:
	_rays.clear()
	_wheels.clear()
	if model != null:
		_wheels = model.wheels.duplicate()

	var half_track := track_width * 0.5
	var half_base := wheel_base * 0.5
	var offsets := [
		Vector3(-half_track, 0.0, -half_base), Vector3(half_track, 0.0, -half_base),
		Vector3(-half_track, 0.0, half_base), Vector3(half_track, 0.0, half_base),
	]
	for i in offsets.size():
		var ray := RayCast3D.new()
		ray.name = "WheelRay%d" % i
		ray.position = Vector3(offsets[i].x, 0.62, offsets[i].z)
		ray.target_position = Vector3(0.0, -(suspension_rest_dist + wheel_radius), 0.0)
		ray.add_exception(self)
		ray.collide_with_areas = false
		add_child(ray)
		_rays.append(ray)


func _setup_effects() -> void:
	if not dust_enabled:
		return
	var soft := _soft_blob_texture(48)
	var dust_mat := StandardMaterial3D.new()
	dust_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dust_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dust_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	dust_mat.billboard_keep_scale = true
	dust_mat.vertex_color_use_as_albedo = true
	dust_mat.albedo_color = Color(0.62, 0.55, 0.45, 0.34)
	dust_mat.albedo_texture = soft
	dust_mat.disable_receive_shadows = true

	for z in [wheel_base * 0.5, -wheel_base * 0.5]:
		var emitter := GPUParticles3D.new()
		emitter.amount = 28
		emitter.lifetime = 1.1
		emitter.local_coords = false
		emitter.emitting = false
		emitter.position = Vector3(0.0, 0.12, z)
		emitter.visibility_aabb = AABB(Vector3(-9, -3, -9), Vector3(18, 10, 18))

		var process := ParticleProcessMaterial.new()
		process.direction = Vector3(0, 1, 1)
		process.spread = 55.0
		process.initial_velocity_min = 2.0
		process.initial_velocity_max = 6.5
		process.gravity = Vector3(0, -1.6, 1.2)
		process.scale_min = 0.6
		process.scale_max = 1.7
		process.damping_min = 2.0
		process.damping_max = 3.5
		var curve := Curve.new()
		curve.add_point(Vector2(0.0, 0.35))
		curve.add_point(Vector2(0.35, 1.0))
		curve.add_point(Vector2(1.0, 0.0))
		var curve_tex := CurveTexture.new()
		curve_tex.curve = curve
		process.scale_curve = curve_tex
		var gradient := Gradient.new()
		gradient.set_color(0, Color(0.62, 0.55, 0.45, 0.0))
		gradient.add_point(0.18, Color(0.60, 0.53, 0.43, 0.55))
		gradient.set_color(gradient.get_point_count() - 1, Color(0.72, 0.68, 0.62, 0.0))
		var ramp := GradientTexture1D.new()
		ramp.gradient = gradient
		process.color_ramp = ramp
		emitter.process_material = process

		var quad := QuadMesh.new()
		quad.size = Vector2(1.5, 1.5)
		quad.material = dust_mat
		emitter.draw_pass_1 = quad
		add_child(emitter)
		_dust.append(emitter)

	if exhaust_pops:
		_build_exhaust()


func _build_exhaust() -> void:
	_flame = GPUParticles3D.new()
	_flame.name = "ExhaustFlame"
	_flame.amount = 12
	_flame.lifetime = 0.23
	_flame.emitting = false
	_flame.local_coords = false
	_flame.position = Vector3(0.42, 0.34, 2.16)
	_flame.visibility_aabb = AABB(Vector3(-2, -2, -2), Vector3(4, 4, 4))

	var process := ParticleProcessMaterial.new()
	process.direction = Vector3(0, 0.1, 1)
	process.spread = 12.0
	process.initial_velocity_min = 4.0
	process.initial_velocity_max = 9.0
	process.gravity = Vector3.ZERO
	process.scale_min = 0.4
	process.scale_max = 1.0
	process.damping_min = 6.0
	process.damping_max = 10.0
	var gradient := Gradient.new()
	gradient.set_color(0, Color(1.0, 0.85, 0.4, 1.0))
	gradient.add_point(0.4, Color(1.0, 0.42, 0.08, 0.85))
	gradient.set_color(2, Color(0.35, 0.1, 0.02, 0.0))
	var ramp := GradientTexture1D.new()
	ramp.gradient = gradient
	process.color_ramp = ramp
	_flame.process_material = process

	var flame_mat := StandardMaterial3D.new()
	flame_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flame_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	flame_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	flame_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	flame_mat.billboard_keep_scale = true
	flame_mat.vertex_color_use_as_albedo = true
	flame_mat.albedo_texture = _soft_blob_texture(32)
	var quad := QuadMesh.new()
	quad.size = Vector2(0.42, 0.42)
	quad.material = flame_mat
	_flame.draw_pass_1 = quad
	add_child(_flame)

	_rear_light = OmniLight3D.new()
	_rear_light.position = Vector3(0.42, 0.4, 2.5)
	_rear_light.light_color = Color("ff7a18")
	_rear_light.light_energy = 0.0
	_rear_light.omni_range = 5.0
	add_child(_rear_light)


# -------------------------------------------------------------------- input ---

func _sync_assists() -> void:
	var a := Rally.assists
	counter_steer_assist = clampf(float(a.get("countersteer", counter_steer_assist)), 0.0, 1.0)
	traction_control = clampf(float(a.get("traction", traction_control)), 0.0, 1.0)
	abs_assist = clampf(float(a.get("abs", abs_assist)), 0.0, 1.0)


## Keys are digital, so they are ramped into analogue values: a tap gives a
## partial input instead of an instant full-lock swerve.
func _read_input(delta: float) -> void:
	if not drive_enabled:
		throttle_input = move_toward(throttle_input, 0.0, coast_rate * delta)
		steer_input = move_toward(steer_input, 0.0, steer_return_rate * delta)
		return

	var raw_throttle := clampf(
		Input.get_action_strength(&"rally_accelerate")
		- Input.get_action_strength(&"rally_brake"), -1.0, 1.0)
	var raw_steer := clampf(
		Input.get_action_strength(&"rally_right")
		- Input.get_action_strength(&"rally_left"), -1.0, 1.0)

	if absf(raw_throttle) > 0.05:
		var rate := throttle_rate if raw_throttle > 0.0 else brake_rate
		throttle_input = move_toward(throttle_input, raw_throttle, rate * delta)
	else:
		throttle_input = move_toward(throttle_input, 0.0, coast_rate * delta)

	if absf(raw_steer) > 0.05:
		steer_input = move_toward(steer_input, raw_steer, steer_rate * delta)
	else:
		steer_input = move_toward(steer_input, 0.0, steer_return_rate * delta)


func place_at(point: Vector3, forward: Vector3) -> void:
	_heading = atan2(-forward.x, -forward.z)
	global_transform = Transform3D(Basis(Vector3.UP, _heading), point + Vector3.UP * (suspension_rest_dist + 0.04))
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	_along = 0.0
	_steer = 0.0
	airtime = 0.0
	_flip_timer = 0.0
	speed_kmh = 0.0
	gear = 1
	rpm = rpm_idle
	_wheel_spin = 0.0
	_alignment = 0.0
	_rewind.clear()
	_rewind_accum = 0.0


# ------------------------------------------------------------------ physics ---

func _physics_process(delta: float) -> void:
	if hold:
		linear_velocity = Vector3.ZERO
		angular_velocity = Vector3.ZERO
		speed_kmh = 0.0
		return

	# Rewind: replay the last few seconds instead of resetting to the split.
	if allow_rewind and Input.is_action_pressed(&"rally_rewind") and not _rewind.is_empty():
		_step_rewind()
		return
	_record_rewind(delta)

	_read_input(delta)
	_sync_assists()

	var up := global_transform.basis.y
	var forward := -global_transform.basis.z
	_along = linear_velocity.dot(forward)
	speed_kmh = linear_velocity.length() * 3.6

	# Steering lock shrinks with speed to exactly what the front tyres can use,
	# so the wheel always does something instead of ploughing.
	var steer_limit := deg_to_rad(max_steer_angle)
	if grip_limited_steer:
		var speed_sq := maxf(pow(maxf(absf(_along), 1.6), 2.0), 1.0)
		steer_limit = minf(steer_limit, atan(wheel_base * cornering_g * 9.81 / speed_sq))
		steer_limit = maxf(steer_limit, deg_to_rad(1.1))
	var target_steer := steer_limit * steer_input + _alignment * deg_to_rad(18.0)
	if absf(steer_input) > 0.05 and _along < -0.5:
		target_steer = -target_steer   # steering inverts in reverse
	_steer = target_steer

	# Counter-steer assist: point the front wheels down the road the car is
	# actually travelling, so a slide is catchable without a wheel.
	var assist_steer := 0.0
	if counter_steer_assist > 0.0 and speed_kmh > 16.0:
		var travel := Vector3(linear_velocity.x, 0.0, linear_velocity.z)
		if travel.length() > 3.0:
			var flat_forward := Vector3(forward.x, 0.0, forward.z).normalized()
			var flat_right := flat_forward.cross(Vector3.UP)
			var slip_angle := atan2(travel.dot(flat_right), travel.dot(flat_forward))
			assist_steer = clampf(slip_angle, -0.4, 0.4) * counter_steer_assist * 0.6
	var front_steer := clampf(_steer + assist_steer, -0.6, 0.6)

	var handbrake := drive_enabled and Input.is_action_pressed(&"rally_handbrake")
	var grounded_wheels := 0
	var total_grip_force := 0.0
	var drive_force_total := 0.0
	var forward_speed := _along
	var max_speed := max_speed_kmh / 3.6
	var throttle := throttle_input if drive_enabled else 0.0
	var braking := false

	if throttle < 0.0 and forward_speed > 1.5:
		braking = true

	var rear_slip := 0.0
	_wheel_spin = fmod(_wheel_spin + forward_speed * delta / wheel_radius, TAU)
	for i in _rays.size():
		var ray := _rays[i]
		var is_front := i < 2
		var wheel := _wheels[i] if i < _wheels.size() else null

		ray.force_raycast_update()
		if not ray.is_colliding():
			if wheel != null:
				_place_wheel(wheel, ray.to_global(ray.target_position), up,
					front_steer * (1.0 if is_front else 0.0))
			continue

		grounded_wheels += 1
		var hit := ray.get_collision_point()
		var normal := ray.get_collision_normal()
		if normal.y < 0.2:
			continue

		var distance := ray.global_position.distance_to(hit)
		var compression := clampf(suspension_rest_dist - distance, 0.0, suspension_rest_dist)
		var contact_vel := _point_velocity(hit)
		var up_vel := contact_vel.dot(normal)

		var spring := compression * spring_strength - up_vel * spring_damper
		spring = clampf(spring, 0.0, max_suspension_force)
		apply_force(normal * spring, hit - global_position)

		if wheel != null:
			_place_wheel(wheel, hit + normal * wheel_radius, normal,
				front_steer * (1.0 if is_front else 0.0))

		# --- tyre frame -----------------------------------------------------
		var wheel_forward := (forward - normal * forward.dot(normal))
		if wheel_forward.length_squared() < 0.01:
			wheel_forward = forward
		wheel_forward = wheel_forward.normalized()
		# +front_steer is a right-hand lock: rotating -Z by +angle about up
		# turns left, so the tyre frame uses the negative angle.
		if is_front:
			wheel_forward = wheel_forward.rotated(normal, -front_steer)
		var wheel_right := wheel_forward.cross(normal).normalized()
		var lateral_speed := contact_vel.dot(wheel_right)

		var surface := _surface_grip(ray.get_collider())
		var mu := base_lateral_grip * surface * 1.5
		if not is_front and handbrake:
			mu = handbrake_grip * surface * 1.5

		var load := maxf(spring, 0.0)
		var max_lateral := load * mu
		# Critical damping of the contact patch, clamped by the friction circle.
		var wanted := -lateral_speed * (mass * 0.09) / maxf(delta, 0.0001) * (0.22 + mu * 0.55)
		var lateral_impulse := clampf(wanted, -max_lateral, max_lateral)
		apply_force(wheel_right * lateral_impulse, hit - global_position)
		total_grip_force += absf(lateral_impulse)

		if not is_front and absf(lateral_speed) > 2.2:
			rear_slip = maxf(rear_slip, clampf(absf(lateral_speed) / 12.0, 0.0, 1.0))

		# --- longitudinal ---------------------------------------------------
		# Combined-slip budget: a sliding tyre still puts a share of its grip
		# down the road, instead of the lateral force eating all of it.
		var used := clampf(absf(lateral_impulse) / maxf(max_lateral, 1.0), 0.0, 1.0)
		var available := max_lateral * maxf(1.0 - used * 0.75, 0.28)
		var driven := true
		if is_front and drive_split_front <= 0.001:
			driven = false
		if not is_front and drive_split_front >= 0.999:
			driven = false

		if driven and throttle > 0.0 and forward_speed < max_speed:
			var share := drive_split_front if is_front else 1.0 - drive_split_front
			var force := engine_power * (1.0 - engine_wear * 0.4) * share * throttle
			if traction_control > 0.0:
				# Cut torque as the tyres approach the limit of adhesion.
				force *= lerpf(1.0, clampf(1.0 - used * 0.6, 0.45, 1.0), traction_control)
			force = minf(force, available * 0.97 + 250.0)
			apply_force(wheel_forward * force, hit - global_position)
			drive_force_total += force

		if braking and throttle < 0.0:
			var share := 0.5 if is_front else 0.5
			var force := braking_force * share * absf(throttle)
			if abs_assist > 0.0 and absf(forward_speed) < 2.2:
				force *= 1.0 - abs_assist * clampf(1.0 - absf(forward_speed) / 2.2, 0.0, 1.0)
			force = minf(force, available * 1.05)
			apply_force(-wheel_forward * force, hit - global_position)
		elif throttle < 0.0 and forward_speed <= 1.5:
			var share := drive_split_front if is_front else 1.0 - drive_split_front
			if share > 0.0:
				var force := minf(reverse_power * share * absf(throttle), available)
				apply_force(-wheel_forward * force, hit - global_position)

	# --- anti-roll bars ------------------------------------------------------
	if grounded_wheels >= 2:
		var roll := global_transform.basis.x.dot(Vector3.UP)
		apply_torque(-global_transform.basis.z * roll * anti_roll_stiffness)

	# --- chassis-level aero, drag and stability ------------------------------
	var velocity := linear_velocity
	var planar := Vector3(velocity.x, 0.0, velocity.z)
	if planar.length() > 0.1:
		apply_central_force(-planar.normalized() * planar.length_squared() * drag_coefficient)
	if grounded_wheels > 0:
		apply_central_force(-Vector3.UP * downforce * clampf(planar.length() / maxf(max_speed, 1.0), 0.0, 1.0))
		apply_central_force(-Vector3.UP * mass * 9.8 * 0.22)   # keeps the springs seated

	# Hands off the wheel, the car should straighten instead of spinning.
	if grounded_wheels >= 2:
		var yaw_rate := angular_velocity.dot(Vector3.UP)
		var settle := lerpf(0.25, 1.0, counter_steer_assist)
		# A handbrake pull or a committed steering input is the player asking
		# for yaw. Damping it away makes the car feel planted but inert; on the
		# handbrake it turned a rotation into a straight-line brake.
		if handbrake:
			settle *= 0.18
		elif absf(steer_input) > 0.35 and absf(_along) < 32.0:
			settle *= 0.55
		apply_torque(-Vector3.UP * yaw_rate * yaw_damping * settle)
		if counter_steer_assist > 0.0 and absf(steer_input) < 0.15 and speed_kmh > 25.0:
			# Gentle self-centring of the whole car, not just the rack.
			var forward_flat := Vector3(forward.x, 0.0, forward.z).normalized()
			var side := velocity.dot(forward_flat.cross(Vector3.UP))
			apply_central_force(-forward_flat.cross(Vector3.UP) * side * mass * 0.5 * counter_steer_assist)

	if handbrake and grounded_wheels >= 2 and speed_kmh > 18.0:
		# Positive steer is a right lock, and a right lock yaws the car negative
		# about +Y. The assist has to pull *into* the turn: with the sign the
		# other way it cancelled the rear tyres' own yaw moment, and a handbrake
		# pull scrubbed speed in a straight line instead of rotating the car.
		apply_torque(-Vector3.UP * steer_input * drift_assist_torque)

	# --- airborne bookkeeping ------------------------------------------------
	if grounded_wheels == 0:
		if not _was_airborne:
			_was_airborne = true
			_airborne_peak = 0.0
		airtime += delta
		_airborne_peak = maxf(_airborne_peak, -linear_velocity.y)
		angular_damp = 0.25
	else:
		if _was_airborne and airtime > 0.25:
			landed.emit(_airborne_peak)
			# Landing hard is a suspension hit, but only past a real drop.
			if _airborne_peak > landing_damage_threshold:
				suspension_wear = clampf(suspension_wear + minf(
					(_airborne_peak - landing_damage_threshold) * damage_sensitivity,
					max_impact_damage * 0.6), 0.0, 1.0)
		_was_airborne = false
		airtime = 0.0
		angular_damp = 3.0
	grounded = grounded_wheels

	slip = clampf(rear_slip * 0.75 + absf(_steer) * clampf(speed_kmh / 90.0, 0.0, 1.0) * 0.35, 0.0, 1.0)

	_update_gearbox(delta)
	_update_effects(delta, throttle, handbrake, grounded_wheels)
	_update_grime(delta)
	telemetry_updated.emit(speed_kmh, hud_gear(), rpm, damage_pct())

	# Upside down and stuck? Nudge it back onto its wheels.
	if up.y < 0.25 and linear_velocity.length() < 4.0 and grounded_wheels == 0:
		_flip_timer += delta
		if _flip_timer > 2.0:
			_flip_timer = 0.0
			_recover_upright()
	else:
		_flip_timer = 0.0


func _place_wheel(wheel: Node3D, hub: Vector3, normal: Vector3, steer: float) -> void:
	# The wheel's local -Z must point where the car points: a yaw of
	# atan2(-z.x, -z.z) would turn every wheel 180 degrees and put the rims on
	# the inboard face.
	var yaw := atan2(global_transform.basis.z.x, global_transform.basis.z.z) - steer
	wheel.global_transform = Transform3D(
		Basis(normal, yaw) * Basis(Vector3.RIGHT, _wheel_spin), hub)


func _point_velocity(point: Vector3) -> Vector3:
	return linear_velocity + angular_velocity.cross(point - global_position)


## Radial alpha blob, generated at runtime so the project stays bitmap-free.
func _soft_blob_texture(size: int) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var centre := (size - 1) * 0.5
	for y in size:
		for x in size:
			var d := Vector2(x - centre, y - centre).length() / centre
			var a := clampf(1.0 - d, 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, a * a))
	return ImageTexture.create_from_image(img)


func _surface_grip(collider: Object) -> float:
	if collider == null or not (collider is Node):
		return 0.92
	var node := collider as Node
	if node.is_in_group("tarmac"):
		return 1.18
	if node.is_in_group("mud"):
		return 0.74
	if node.is_in_group("snow"):
		return 0.6
	return 0.92


# ------------------------------------------------------------------ systems ---

## Speed-driven gearbox: the gear is a lookup from road speed, so shifts cost
## a single frame instead of waiting for an rpm threshold and a timer.
func _update_gearbox(delta: float) -> void:
	if _along < -0.8:
		gear = 0
	elif absf(_along) < 0.35 and throttle_input <= 0.0:
		gear = 0
	elif gear <= 0:
		gear = 1

	if gear <= 0:
		rpm = lerpf(rpm, rpm_idle + absf(throttle_input) * 3200.0, 1.0 - exp(-delta * 14.0))
		_gear_timer = 0.0
		return

	# Upshift as soon as the gear is used up; downshift with hysteresis so a
	# gear does not flicker at the threshold.
	var target_gear := 1
	for g in range(1, GEAR_TOP_KMH.size()):
		if speed_kmh >= GEAR_TOP_KMH[g]:
			target_gear = g + 1
	target_gear = mini(target_gear, GEAR_TOP_KMH.size() - 1)
	if target_gear < gear and speed_kmh > GEAR_TOP_KMH[gear - 1] * 0.82:
		target_gear = gear
	gear = target_gear
	_gear_timer += delta

	var low: float = GEAR_TOP_KMH[gear - 1]
	var high: float = GEAR_TOP_KMH[mini(gear, GEAR_TOP_KMH.size() - 1)]
	var ratio := clampf((speed_kmh - low) / maxf(high - low, 1.0), 0.0, 1.0)
	var wanted := rpm_idle + ratio * (rpm_limit - rpm_idle)
	if gear == 1:
		wanted = maxf(wanted, rpm_idle + throttle_input * 2200.0)
	# The needle snaps: a lazy needle reads as a lazy car.
	rpm = lerpf(rpm, clampf(wanted, rpm_idle, rpm_limit + 150.0), 1.0 - exp(-delta * 26.0))


func damage_pct() -> float:
	return clampf((engine_wear + suspension_wear) * 50.0, 0.0, 100.0)


## 0..1 wear carried between stages; damage_pct() is just this * 100.
func wear_value() -> float:
	return clampf((engine_wear + suspension_wear) * 0.5, 0.0, 1.0)


## Restores the car to a given wear level, e.g. from the previous stage.
func apply_wear(wear: float) -> void:
	var level := clampf(wear, 0.0, 1.0)
	engine_wear = level
	suspension_wear = level


func _on_body_entered(body: Node) -> void:
	# Ground contact is a landing or a scrape, not a crash. It fires on every
	# crest and ditch and used to eat the whole car in one automated run; the
	# springs absorb it, and only a hard touchdown costs suspension below.
	if body != null and body.is_in_group("ground"):
		return
	_apply_impact(linear_velocity.length())


## One impact's worth of wear, capped so no single contact ends an event.
func _apply_impact(speed: float) -> void:
	if speed < impact_threshold:
		return
	var dmg := minf((speed - impact_threshold) * damage_sensitivity, max_impact_damage)
	if dmg <= 0.0:
		return
	engine_wear = clampf(engine_wear + dmg * 0.5, 0.0, 1.0)
	suspension_wear = clampf(suspension_wear + dmg * 0.7, 0.0, 1.0)
	_alignment = clampf(_alignment + randf_range(-0.06, 0.06) * dmg / 0.2, -0.16, 0.16)
	_trigger_rumble(0.8, 1.0, 0.3)


func _trigger_rumble(weak: float, strong: float, duration: float) -> void:
	if Input.get_connected_joypads().size() > 0:
		Input.start_joy_vibration(0, weak, strong, duration)


func _record_rewind(delta: float) -> void:
	if not allow_rewind:
		return
	_rewind_accum += delta
	var step := 1.0 / REWIND_HZ
	if _rewind_accum < step:
		return
	_rewind_accum = 0.0
	_rewind.append({
		"transform": global_transform,
		"linear": linear_velocity,
		"angular": angular_velocity,
		"spin": _wheel_spin,
	})
	var cap := int(rewind_seconds * REWIND_HZ)
	if _rewind.size() > cap:
		_rewind.pop_front()


func _step_rewind() -> void:
	# Two frames per physics tick, so holding the key rewinds at double speed.
	for i in 2:
		if _rewind.is_empty():
			break
		var frame: Dictionary = _rewind.pop_back()
		var xform: Transform3D = frame["transform"]
		xform.origin.y += 0.02
		global_transform = xform
		linear_velocity = frame["linear"] * 0.5
		angular_velocity = frame["angular"] * 0.5
		_wheel_spin = frame["spin"]
	speed_kmh = linear_velocity.length() * 3.6
	_along = linear_velocity.dot(-global_transform.basis.z)


func _update_effects(delta: float, throttle: float, handbrake: bool, grounded_wheels: int) -> void:
	if dust_enabled and not _dust.is_empty():
		var emitting := grounded_wheels >= 2 and (slip > 0.32 or (speed_kmh > 25.0 and throttle > 0.2))
		if handbrake:
			emitting = true
		for emitter in _dust:
			emitter.emitting = emitting

	if _flame != null:
		var pop := rpm > 5200.0 and throttle <= 0.0 and speed_kmh > 55.0 and grounded_wheels >= 2
		_flame.emitting = pop
		if _rear_light != null:
			_rear_light.light_energy = lerpf(_rear_light.light_energy, 2.4 if pop else 0.0, 1.0 - exp(-delta * 18.0))


func _update_grime(delta: float) -> void:
	_grime = minf(_grime + absf(_along) * delta / 1000.0 * grime_per_km, 1.0)
	if model != null:
		model.apply_grime(_grime)


func _recover_upright() -> void:
	var point := global_position + Vector3.UP * 1.2
	var forward := -global_transform.basis.z
	forward.y = 0.0
	if forward.length_squared() < 0.01:
		forward = Vector3.FORWARD
	place_at(point, forward.normalized())


## HUD convention: -1 reverse, 0 neutral, 1..6 forward gears.
func hud_gear() -> int:
	if _along < -0.8:
		return -1
	if gear <= 0:
		return 0
	return gear
