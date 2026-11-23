extends Node3D
## Headless handling test — skidpad, slalom and handbrake.
##
## Drives the real RallyCar (same script, same corner model, same assists) on a
## flat friction surface and reports what the tyres actually do in a corner:
##
##   skidpad   steady-state yaw rate, lateral g and turn radius at 62 km/h
##   slalom    peak yaw rate / sideslip over alternating steer inputs at 72 km/h
##   handbrake yaw gained and speed scrubbed over a 1.1 s handbrake pull
##
## Straight-line acceleration says nothing about cornering: the combined-slip
## budget and the lateral damping only matter once the car is loaded sideways.
##
##   godot --headless --path . res://tests/handling/handling.tscn
##
## Exit code is 0 when every threshold passes, 1 otherwise, so it can gate a
## build. Thresholds are in LIMITS below.

const CAR_SCRIPT := preload("res://game/stage/rally_car.gd")
const CAR_MODEL := preload("res://game/car_rally.tscn")

const SKIDPAD_KMH := 62.0
const SLALOM_KMH := 72.0
const HANDBRAKE_KMH := 78.0

## [min, max]; a missing key is not checked.
const LIMITS := {
	"skidpad_yaw": [20.0, 140.0],       ## deg/s — must rotate, must not spin
	"skidpad_lat_g": [0.7, 1.4],        ## steady lateral g on gravel
	"skidpad_slip": [-25.0, 25.0],      ## deg — a skidpad is not a drift
	"skidpad_speed_loss": [0.0, 22.0],  ## km/h lost while cornering
	"slalom_yaw": [12.0, 140.0],
	"slalom_slip": [-40.0, 40.0],       ## deg — beyond this it is a spin
	"slalom_end_speed": [40.0, 120.0],  ## km/h — still driving out of it
	"handbrake_yaw_gain": [30.0, 400.0],## deg/s added by the pull
	"handbrake_scrub": [3.0, 55.0],     ## km/h lost during the pull
	"handbrake_slip": [10.0, 70.0],     ## deg — rotates without spinning out
}

var car: RallyCar
var _fails: Array[String] = []
var _results := {}


func _ready() -> void:
	_build_ground()
	car = _spawn_car()
	await _settle(1.2)

	await _skidpad()
	await _slalom()
	await _handbrake()

	_report()
	get_tree().quit(1 if not _fails.is_empty() else 0)


# ------------------------------------------------------------------ fixture ---

func _build_ground() -> void:
	var body := StaticBody3D.new()
	body.name = "Ground"
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(600.0, 2.0, 600.0)
	shape.shape = box
	body.add_child(shape)
	body.position = Vector3(0.0, -1.0, 0.0)
	# No surface group: _surface_grip() falls back to the 0.92 gravel value,
	# which is what most of these stages are driven on.
	add_child(body)

	var mesh_instance := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(600.0, 600.0)
	mesh_instance.mesh = plane
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("6b6a63")
	mesh_instance.material_override = mat
	add_child(mesh_instance)


func _spawn_car() -> RallyCar:
	var body := RigidBody3D.new()
	body.name = "Car"
	body.set_script(CAR_SCRIPT)

	var collider := CollisionShape3D.new()
	collider.name = "Collider"
	var box := BoxShape3D.new()
	box.size = Vector3(1.86, 1.10, 4.28)
	collider.shape = box
	collider.position = Vector3(0.0, 0.71, 0.0)
	body.add_child(collider)

	var model := CAR_MODEL.instantiate() as Node3D
	model.name = "Model"
	model.position = Vector3(0.0, -0.045, 0.0)
	body.add_child(model)

	add_child(body)
	var rally_car := body as RallyCar
	rally_car.place_at(Vector3.ZERO, Vector3.FORWARD)
	return rally_car


func _settle(seconds: float) -> void:
	_release_all()
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < end:
		await get_tree().physics_frame


func _reset(at: Vector3 = Vector3.ZERO) -> void:
	_release_all()
	car.place_at(at, Vector3.FORWARD)
	car.engine_wear = 0.0
	car.suspension_wear = 0.0
	await _settle(1.0)


# -------------------------------------------------------------------- input ---

func _release_all() -> void:
	for action in [&"rally_accelerate", &"rally_brake", &"rally_left", &"rally_right",
			&"rally_handbrake"]:
		Input.action_release(action)


func _set_steer(amount: float) -> void:
	# amount: +1 right, -1 left, 0 centred. Digital keys, analogue strength.
	Input.action_release(&"rally_left")
	Input.action_release(&"rally_right")
	if amount > 0.02:
		Input.action_press(&"rally_right", clampf(amount, 0.0, 1.0))
	elif amount < -0.02:
		Input.action_press(&"rally_left", clampf(-amount, 0.0, 1.0))


func _set_handbrake(on: bool) -> void:
	if on:
		Input.action_press(&"rally_handbrake", 1.0)
	else:
		Input.action_release(&"rally_handbrake")


## Closed-loop speed hold, so a cornering test measures cornering and not a
## driver who lifted or floored it.
func _hold_speed(target_kmh: float) -> void:
	var error := target_kmh - car.speed_kmh
	if error > 1.5:
		Input.action_press(&"rally_accelerate", clampf(error / 14.0, 0.22, 1.0))
	else:
		Input.action_release(&"rally_accelerate")


func _reach_speed(target_kmh: float, timeout: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(timeout * 1000.0)
	Input.action_press(&"rally_accelerate", 1.0)
	while car.speed_kmh < target_kmh and Time.get_ticks_msec() < deadline:
		await get_tree().physics_frame
	return car.speed_kmh >= target_kmh - 1.0


# ------------------------------------------------------------------- meters ---

func _new_meter() -> Dictionary:
	return {
		"yaw_abs": 0.0, "yaw_peak": 0.0, "lat_g": 0.0, "slip_peak": 0.0,
		"speed_min": 999.0, "speed_max": 0.0, "samples": 0, "radius": 0.0,
	}


func _sample(meter: Dictionary) -> void:
	var velocity := car.linear_velocity
	var planar := Vector2(velocity.x, velocity.z)
	var speed := planar.length()
	var yaw := car.angular_velocity.y
	var forward := -car.global_transform.basis.z
	var right := forward.cross(Vector3.UP).normalized()
	var slip := rad_to_deg(atan2(velocity.dot(right), velocity.dot(forward)))
	var lat_g := speed * absf(yaw) / 9.81

	meter["yaw_abs"] += absf(rad_to_deg(yaw))
	meter["yaw_peak"] = maxf(float(meter["yaw_peak"]), absf(rad_to_deg(yaw)))
	meter["lat_g"] += lat_g
	meter["slip_peak"] = maxf(float(meter["slip_peak"]), absf(slip))
	meter["speed_min"] = minf(float(meter["speed_min"]), car.speed_kmh)
	meter["speed_max"] = maxf(float(meter["speed_max"]), car.speed_kmh)
	meter["samples"] += 1
	if absf(yaw) > 0.05:
		meter["radius"] = speed / absf(yaw)


func _mean(meter: Dictionary, key: String) -> float:
	var n := maxi(int(meter["samples"]), 1)
	return float(meter[key]) / float(n)


# -------------------------------------------------------------------- tests ---

func _skidpad() -> void:
	await _reset()
	if not await _reach_speed(SKIDPAD_KMH, 14.0):
		_fails.append("skidpad: could not reach %.0f km/h" % SKIDPAD_KMH)

	# Feed the wheel in and let the body settle before measuring.
	var warm := 0
	while warm < 90:
		await get_tree().physics_frame
		_set_steer(1.0)
		_hold_speed(SKIDPAD_KMH)
		warm += 1

	var meter := _new_meter()
	var frames := 0
	while frames < 150:
		await get_tree().physics_frame
		_set_steer(1.0)
		_hold_speed(SKIDPAD_KMH)
		_sample(meter)
		frames += 1
	_release_all()

	_results["skidpad_yaw"] = _mean(meter, "yaw_abs")
	_results["skidpad_lat_g"] = _mean(meter, "lat_g")
	_results["skidpad_slip"] = float(meter["slip_peak"])
	_results["skidpad_radius"] = float(meter["radius"])
	_results["skidpad_speed_loss"] = SKIDPAD_KMH - float(meter["speed_min"])


func _slalom() -> void:
	await _reset()
	await _reach_speed(SLALOM_KMH, 14.0)

	var meter := _new_meter()
	var frames := 0
	var leg := 0
	while frames < 480:
		await get_tree().physics_frame
		# Full lock, 6 legs of 0.75 s: fast enough that the car has to change
		# direction before it has finished settling from the last input.
		leg = frames / 45
		_set_steer(1.0 if leg % 2 == 0 else -1.0)
		_hold_speed(SLALOM_KMH)
		_sample(meter)
		frames += 1
	_release_all()

	_results["slalom_yaw"] = _mean(meter, "yaw_abs")
	_results["slalom_yaw_peak"] = float(meter["yaw_peak"])
	_results["slalom_slip"] = float(meter["slip_peak"])
	_results["slalom_end_speed"] = car.speed_kmh
	_results["slalom_speed_loss"] = SLALOM_KMH - float(meter["speed_min"])


func _handbrake() -> void:
	await _reset()
	await _reach_speed(HANDBRAKE_KMH, 14.0)

	# Straight-line yaw reference: any yaw here is the car being unstable.
	var base := _new_meter()
	var frames := 0
	while frames < 30:
		await get_tree().physics_frame
		_hold_speed(HANDBRAKE_KMH)
		_sample(base)
		frames += 1

	var start_speed := car.speed_kmh
	var pull := _new_meter()
	frames = 0
	while frames < 66:
		await get_tree().physics_frame
		_set_steer(1.0)
		_set_handbrake(true)
		Input.action_release(&"rally_accelerate")
		_sample(pull)
		frames += 1
	_set_handbrake(false)
	_release_all()

	_results["handbrake_yaw_base"] = _mean(base, "yaw_abs")
	_results["handbrake_yaw"] = float(pull["yaw_peak"])
	_results["handbrake_yaw_gain"] = float(pull["yaw_peak"]) - _mean(base, "yaw_abs")
	_results["handbrake_scrub"] = start_speed - car.speed_kmh
	_results["handbrake_slip"] = float(pull["slip_peak"])


# ------------------------------------------------------------------- report ---

func _report() -> void:
	print("")
	print("HANDLING  surface=gravel  mass=%.0f kg" % car.mass)
	print("  skidpad   yaw %.1f deg/s   lat %.2f g   radius %.1f m   slip %.1f deg   loss %.1f km/h"
		% [_results["skidpad_yaw"], _results["skidpad_lat_g"], _results["skidpad_radius"],
			_results["skidpad_slip"], _results["skidpad_speed_loss"]])
	print("  slalom    yaw %.1f deg/s (peak %.1f)   slip %.1f deg   loss %.1f km/h   out %.1f km/h"
		% [_results["slalom_yaw"], _results["slalom_yaw_peak"], _results["slalom_slip"],
			_results["slalom_speed_loss"], _results["slalom_end_speed"]])
	print("  handbrake yaw %.1f deg/s (base %.1f, gain %.1f)   scrub %.1f km/h   slip %.1f deg"
		% [_results["handbrake_yaw"], _results["handbrake_yaw_base"],
			_results["handbrake_yaw_gain"], _results["handbrake_scrub"],
			_results["handbrake_slip"]])

	for key in LIMITS:
		var limits: Array = LIMITS[key]
		var value := float(_results.get(key, 0.0))
		if value < float(limits[0]) or value > float(limits[1]):
			_fails.append("%s = %.2f outside [%.1f, %.1f]" % [key, value,
				float(limits[0]), float(limits[1])])

	if _fails.is_empty():
		print("HANDLING_PASS")
	else:
		for failure in _fails:
			print("HANDLING_FAIL  " + failure)
		print("HANDLING_FAILURES %d" % _fails.size())
