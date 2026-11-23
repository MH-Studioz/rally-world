extends Node3D
## Headless damage check — hit math, ground-contact filter and the carry-over.
##
## One automated stage run used to end at 100% damage from terrain contacts
## alone. This pins down the three things that caused it:
##   * terrain contacts must be free (they are landings, not crashes)
##   * a hit under the threshold must cost nothing
##   * no single contact may cost more than the cap
## and checks that wear carries between stages until the service park clears it.
##
##   godot --headless --path . res://tests/damage/damage.tscn

const CAR_SCRIPT := preload("res://game/stage/rally_car.gd")
const CAR_MODEL := preload("res://game/car_rally.tscn")

var _fails: Array[String] = []


func _ready() -> void:
	_build_ground()

	var car := _spawn_car()
	await _settle()

	# 1. Scraping/landing on the terrain body must not damage anything.
	var ground := StaticBody3D.new()
	ground.add_to_group("ground")
	car.linear_velocity = Vector3(0.0, 0.0, -24.0)
	car._on_body_entered(ground)
	_expect("terrain contact is free", car.damage_pct(), 0.0, 0.01)

	# 2. A hit below the 12 m/s threshold is a nudge, not a crash.
	car._apply_impact(11.0)
	_expect("sub-threshold hit is free", car.damage_pct(), 0.0, 0.01)

	# 3. A 20 m/s (72 km/h) impact: (20-12)*0.006 wear, split 50/70.
	car._apply_impact(20.0)
	_expect("20 m/s hit", car.damage_pct(), 2.88, 0.05)

	# 4. A huge impact is capped, so one contact can never end an event.
	var before := car.damage_pct()
	car._apply_impact(60.0)
	_expect("impact cap", car.damage_pct() - before, 3.6, 0.05)

	# 5. Wear carried from the previous stage is on the car at spawn.
	Rally.set_stage_damage(42.0)
	var carried := _spawn_car()
	await _settle()
	_expect("carries stage wear", carried.damage_pct(), 42.0, 0.5)

	# 6. The service park clears it.
	Rally.service_repair()
	_expect("service repair", Rally.stage_damage, 0.0, 0.001)

	# 7. The results screen actually offers the repair and it clears the carry.
	Rally.set_stage_damage(35.0)
	var overlay := load("res://ui/stage_complete.tscn").instantiate() as StageCompleteScreen
	add_child(overlay)
	await get_tree().process_frame
	overlay.show_result(Rally.make_result(18.2, [6.0, 6.1, 6.1], 180.0))
	_expect_true("results shows service park", overlay.service_row.visible)
	_expect_true("repair available", not overlay.repair_button.disabled)
	overlay._repair()
	_expect("repair button clears damage", Rally.stage_damage, 0.0, 0.001)
	_expect_true("repair disabled afterwards", overlay.repair_button.disabled)

	print("")
	print("DAMAGE  hits to rebuild at 60 m/s: %d" % ceili(100.0 / 3.6))
	if _fails.is_empty():
		print("DAMAGE_PASS")
	else:
		for failure in _fails:
			print("DAMAGE_FAIL  " + failure)
		print("DAMAGE_FAILURES %d" % _fails.size())
	get_tree().quit(1 if not _fails.is_empty() else 0)


func _expect_true(label: String, value: bool) -> void:
	print("  %-28s %7s                  %s" % [label, str(value), "ok" if value else "FAIL"])
	if not value:
		_fails.append(label)


func _expect(label: String, actual: float, wanted: float, tolerance: float) -> void:
	var ok := absf(actual - wanted) <= tolerance
	print("  %-28s %7.2f  (want %.2f ±%.2f)  %s" % [label, actual, wanted, tolerance,
		"ok" if ok else "FAIL"])
	if not ok:
		_fails.append("%s: got %.2f want %.2f" % [label, actual, wanted])


func _build_ground() -> void:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(600.0, 2.0, 600.0)
	shape.shape = box
	body.add_child(shape)
	body.position = Vector3(0.0, -1.0, 0.0)
	add_child(body)


func _spawn_car() -> RallyCar:
	var body := RigidBody3D.new()
	body.set_script(CAR_SCRIPT)

	var collider := CollisionShape3D.new()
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


func _settle() -> void:
	for i in 30:
		await get_tree().physics_frame
