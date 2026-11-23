class_name RallyCarModel
extends Node3D
## Procedural Group B rally hatch.
##
## Built at load from a lofted body with a proper beltline, framed glass, wide
## body-coloured arches, and a full trim set: splitter, lamp pod, grille, bonnet
## vents, roof scoop, mirrors, wing, diffuser, mud flaps, exhaust, number
## roundels and wheels with spokes, discs and calipers. No imported meshes and
## no textures; the only bitmap-free trick is runtime-generated materials.
##
## Faces -Z (Godot forward); origin on the ground between the wheels.
##
##   car.set_body_color(Color("#e8edf4"))
##   car.apply_grime(0.4)

@export var body_color := Color("#e9edf2") : set = set_body_color
@export var accent_color := Color("#12b3a4")
@export var glass_color := Color("#16283a")

const WHEEL_RADIUS := 0.39
const WHEEL_WIDTH := 0.28
const WHEEL_X := 0.86
const WHEEL_Z_FRONT := -1.30
const WHEEL_Z_REAR := 1.28

## Body stations, nose (-Z) to tail (+Z):
##   z, y_floor, w_floor, y_shoulder, w_shoulder, y_roof, w_roof
const STATIONS := [
	[-2.14, 0.34, 0.62, 0.76, 0.70, 0.80, 0.60],
	[-2.05, 0.28, 0.68, 0.82, 0.79, 0.84, 0.69],
	[-1.90, 0.24, 0.74, 0.86, 0.86, 0.88, 0.75],
	[-1.62, 0.22, 0.78, 0.90, 0.89, 0.90, 0.79],
	[-1.25, 0.21, 0.80, 0.94, 0.91, 0.93, 0.81],
	[-0.95, 0.21, 0.80, 0.96, 0.92, 1.00, 0.81],
	[-0.68, 0.21, 0.80, 0.96, 0.92, 1.19, 0.79],
	[-0.36, 0.21, 0.80, 0.96, 0.92, 1.33, 0.77],
	[0.00, 0.21, 0.80, 0.96, 0.92, 1.36, 0.77],
	[0.28, 0.21, 0.80, 0.96, 0.92, 1.35, 0.77],
	[0.55, 0.21, 0.80, 0.96, 0.92, 1.29, 0.78],
	[0.78, 0.21, 0.80, 0.96, 0.93, 1.08, 0.80],
	[0.98, 0.21, 0.80, 0.95, 0.93, 1.00, 0.81],
	[1.28, 0.21, 0.79, 0.94, 0.92, 0.98, 0.82],
	[1.60, 0.22, 0.78, 0.92, 0.90, 0.97, 0.82],
	[1.90, 0.24, 0.72, 0.88, 0.86, 0.96, 0.78],
	[2.06, 0.28, 0.66, 0.82, 0.78, 0.94, 0.72],
	[2.16, 0.34, 0.60, 0.76, 0.70, 0.92, 0.64],
]

const BANDS := 14

var wheels: Array[Node3D] = []

const PAINT_SHADER := preload("res://game/car_paint.gdshader")

var _paint: ShaderMaterial
var _body: MeshInstance3D
var _rings: Array = []


func _ready() -> void:
	_build()


# ------------------------------------------------------------------ building ---

func _build() -> void:
	_paint = _paint_material(body_color)
	var trim := _plain(Color("#161d26"), 0.25, 0.6)
	var cladding := _plain(Color("#1c222a"), 0.06, 0.85)
	var glass := _glass_material(glass_color)
	var accent := _paint_material(accent_color)
	var chrome := _plain(Color("#c9d3dd"), 1.0, 0.16)
	var carbon := _plain(Color("#232a33"), 0.35, 0.45)
	var rubber := _plain(Color("#0b0d11"), 0.0, 0.95)
	var rim_metal := _plain(Color("#dbe3ec"), 0.25, 0.34)
	var disc_metal := _plain(Color("#5e656e"), 0.85, 0.45)
	var head := _emissive(Color("#fff6e2"), 4.0)
	var tail := _emissive(Color("#d02a20"), 0.7)
	var amber := _emissive(Color("#ffa41c"), 2.0)

	_body = MeshInstance3D.new()
	_body.name = "Body"
	_body.mesh = _loft(cladding)
	add_child(_body)

	_build_glass(glass)
	_build_arches()
	_build_wheel_wells(cladding)
	_build_nose(trim, carbon, chrome, head, amber)
	_build_sides(trim, cladding, accent, chrome)
	_build_tail(trim, carbon, chrome, tail)
	_build_roof(trim)
	_build_roundels(accent)

	wheels.clear()
	wheels.append(_wheel(Vector3(-WHEEL_X, WHEEL_RADIUS, WHEEL_Z_FRONT), "WheelFL",
		rubber, rim_metal, chrome, disc_metal))
	wheels.append(_wheel(Vector3(WHEEL_X, WHEEL_RADIUS, WHEEL_Z_FRONT), "WheelFR",
		rubber, rim_metal, chrome, disc_metal))
	wheels.append(_wheel(Vector3(-WHEEL_X, WHEEL_RADIUS, WHEEL_Z_REAR), "WheelRL",
		rubber, rim_metal, chrome, disc_metal))
	wheels.append(_wheel(Vector3(WHEEL_X, WHEEL_RADIUS, WHEEL_Z_REAR), "WheelRR",
		rubber, rim_metal, chrome, disc_metal))


func _loft(cladding: Material) -> ArrayMesh:
	var paint := SurfaceTool.new()
	var dark := SurfaceTool.new()
	paint.begin(Mesh.PRIMITIVE_TRIANGLES)
	dark.begin(Mesh.PRIMITIVE_TRIANGLES)

	var rings: Array = []
	for station in STATIONS:
		rings.append(_ring(station))
	_rings = rings

	for i in STATIONS.size() - 1:
		var ref := Vector3(0.0, 0.6, (STATIONS[i][0] + STATIONS[i + 1][0]) * 0.5)
		for band in BANDS:
			var a0: Vector3 = rings[i][band]
			var a1: Vector3 = rings[i][(band + 1) % BANDS]
			var b0: Vector3 = rings[i + 1][band]
			var b1: Vector3 = rings[i + 1][(band + 1) % BANDS]
			if _arch_gap(band, (a0 + a1 + b0 + b1) * 0.25):
				continue
			var tool := dark if _is_underbody(band) else paint
			_add_tri(tool, a0, b0, b1, ref)
			_add_tri(tool, a0, b1, a1, ref)

	_add_cap(paint, rings[0], Vector3(0.0, 0.6, STATIONS[0][0] - 0.4))
	_add_cap(paint, rings[rings.size() - 1], Vector3(0.0, 0.6, STATIONS[STATIONS.size() - 1][0] + 0.4))

	paint.index()
	paint.generate_normals()
	var mesh := paint.commit()
	mesh.surface_set_material(0, _paint)

	dark.index()
	dark.generate_normals()
	dark.commit(mesh)
	mesh.surface_set_material(1, cladding)
	return mesh


## Quads inside a wheel opening are dropped, so the shell has a real arch cut
## out of it instead of a slab with the wheel stuck on the outside.
func _arch_gap(band: int, mid: Vector3) -> bool:
	var side_band := (band >= 1 and band <= 3) or (band >= 11 and band <= 13)
	if not side_band or absf(mid.x) < 0.5:
		return false
	for z in [WHEEL_Z_FRONT, WHEEL_Z_REAR]:
		if Vector2(mid.y - WHEEL_RADIUS, mid.z - z).length() < 0.41:
			return true
	return false


func _is_underbody(band: int) -> bool:
	return band <= 1 or band >= 12


func _ring(station: Array) -> Array[Vector3]:
	var z: float = station[0]
	var yb: float = station[1]
	var wb: float = station[2]
	var ys: float = station[3]
	var ws: float = station[4]
	var yr: float = station[5]
	var wr: float = station[6]

	# Sides stay near-vertical up to the beltline, then tuck in under the roof.
	var points := [
		Vector3(0.0, yb, z),
		Vector3(wb * 0.62, yb, z),
		Vector3(wb * 0.97, yb + 0.06, z),
		Vector3(ws * 0.965, lerpf(yb, ys, 0.7), z),
		Vector3(ws, ys, z),
		Vector3(ws * 0.99, ys + (yr - ys) * 0.36, z),
		Vector3(wr, yr - 0.02, z),
		Vector3(0.0, yr, z),
	]
	var ring: Array[Vector3] = []
	ring.append_array(points)
	for i in range(points.size() - 2, 0, -1):
		var p: Vector3 = points[i]
		ring.append(Vector3(-p.x, p.y, p.z))
	return ring


func _add_tri(tool: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, ref: Vector3) -> void:
	var normal := (b - a).cross(c - a)
	if normal.dot((a + b + c) / 3.0 - ref) > 0.0:
		var swap := b
		b = c
		c = swap
	tool.add_vertex(a)
	tool.add_vertex(b)
	tool.add_vertex(c)


func _add_cap(tool: SurfaceTool, ring: Array, ref: Vector3) -> void:
	var centre := Vector3.ZERO
	for p in ring:
		centre += p
	centre /= float(ring.size())
	for i in ring.size():
		_add_tri(tool, ring[i], ring[(i + 1) % ring.size()], centre, ref)


# --------------------------------------------------------------------- glass ---

## Glass is built as a shell over the body rings rather than as flat quads, so
## it follows the curvature exactly and can never poke through the paint.
func _build_glass(glass: Material) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Side glass: bands 4-5 sit between the beltline and the roof rail.
	_shell(st, 6, 8, 4, 5, Vector3.RIGHT, 0.006)
	_shell(st, 6, 8, 8, 9, Vector3.LEFT, 0.006)
	# Small rear quarter light, with a thick C-pillar behind it.
	_shell(st, 9, 10, 4, 5, Vector3.RIGHT, 0.006)
	_shell(st, 9, 10, 8, 9, Vector3.LEFT, 0.006)
	# Windscreen and hatch glass: the two roof bands.
	_shell(st, 5, 7, 6, 7, Vector3.UP, 0.008)
	_shell(st, 10, 12, 6, 7, Vector3.UP, 0.008)

	st.index()
	st.generate_normals()
	var mesh := st.commit()
	mesh.surface_set_material(0, glass)
	var instance := MeshInstance3D.new()
	instance.name = "Glass"
	instance.mesh = mesh
	add_child(instance)


## Quad strip across body stations [i0, i1) and bands [b0, b1], pushed out
## along `dir` so it sits just proud of the paint.
func _shell(tool: SurfaceTool, i0: int, i1: int, b0: int, b1: int,
		dir: Vector3, offset: float) -> void:
	for i in range(i0, i1):
		for b in range(b0, b1 + 1):
			var a0: Vector3 = _rings[i][b] + dir * offset
			var a1: Vector3 = _rings[i][(b + 1) % BANDS] + dir * offset
			var c0: Vector3 = _rings[i + 1][b] + dir * offset
			var c1: Vector3 = _rings[i + 1][(b + 1) % BANDS] + dir * offset
			var ref := Vector3(0.0, 0.62, (a0.z + c0.z) * 0.5)
			_add_tri(tool, a0, c0, c1, ref)
			_add_tri(tool, a0, c1, a1, ref)


# -------------------------------------------------------------------- arches ---

func _build_wheel_wells(cladding: Material) -> void:
	for z in [WHEEL_Z_FRONT, WHEEL_Z_REAR]:
		for side in [-1.0, 1.0]:
			var well := MeshInstance3D.new()
			well.name = "WheelWell"
			var box := BoxMesh.new()
			box.size = Vector3(0.34, 0.62, 1.06)
			well.mesh = box
			well.material_override = cladding
			well.position = Vector3(side * 0.62, 0.46, z)
			add_child(well)


func _build_arches() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side in [-1.0, 1.0]:
		for z_centre in [WHEEL_Z_FRONT, WHEEL_Z_REAR]:
			_arch(st, side, z_centre)
	st.index()
	st.generate_normals()
	var mesh := st.commit()
	mesh.surface_set_material(0, _paint)
	var instance := MeshInstance3D.new()
	instance.name = "Arches"
	instance.mesh = mesh
	add_child(instance)


func _arch(st: SurfaceTool, side: float, z_centre: float) -> void:
	var segments := 16
	var r_in := 0.50
	var r_out := 0.585
	var x_in: float = side * 0.86
	var x_out: float = side * 1.015
	var base_y := WHEEL_RADIUS + 0.01
	for i in segments:
		var a0 := PI * (0.05 + 0.90 * float(i) / float(segments))
		var a1 := PI * (0.05 + 0.90 * float(i + 1) / float(segments))
		var p0 := _arch_point(a0, r_in, base_y, z_centre)
		var p1 := _arch_point(a1, r_in, base_y, z_centre)
		var q0 := _arch_point(a0, r_out, base_y, z_centre)
		var q1 := _arch_point(a1, r_out, base_y, z_centre)
		var ref := Vector3(0.0, base_y, z_centre)
		_add_tri(st, Vector3(x_out, p0.y, p0.z), Vector3(x_out, p1.y, p1.z),
			Vector3(x_out, q1.y, q1.z), ref)
		_add_tri(st, Vector3(x_out, p0.y, p0.z), Vector3(x_out, q1.y, q1.z),
			Vector3(x_out, q0.y, q0.z), ref)
		_add_tri(st, Vector3(x_in, q0.y, q0.z), Vector3(x_in, q1.y, q1.z),
			Vector3(x_out, q1.y, q1.z), Vector3(0.0, base_y + 0.4, z_centre))
		_add_tri(st, Vector3(x_in, q0.y, q0.z), Vector3(x_out, q1.y, q1.z),
			Vector3(x_out, q0.y, q0.z), Vector3(0.0, base_y + 0.4, z_centre))


func _arch_point(angle: float, radius: float, base_y: float, z_centre: float) -> Vector3:
	return Vector3(0.0, base_y + sin(angle) * radius, z_centre - cos(angle) * radius)


# ---------------------------------------------------------------------- nose ---

func _build_nose(trim: Material, carbon: Material, chrome: Material, head: Material,
		amber: Material) -> void:
	_box("Splitter", Vector3(1.62, 0.05, 0.34), Vector3(0, 0.155, -2.00), carbon)
	_box("SplitterLip", Vector3(1.66, 0.055, 0.06), Vector3(0, 0.185, -2.16), carbon)
	for side in [-1.0, 1.0]:
		_box("Canard", Vector3(0.30, 0.025, 0.18), Vector3(side * 0.76, 0.25, -1.98), carbon)

	# Recessed headlights, grille and bumper travel as one front end.
	_box("NosePanel", Vector3(1.34, 0.42, 0.05), Vector3(0, 0.60, -2.085), trim)
	for side in [-1.0, 1.0]:
		_box("HeadlightBezel", Vector3(0.42, 0.16, 0.04), Vector3(side * 0.40, 0.69, -2.098), trim)
		_box("Headlight", Vector3(0.36, 0.10, 0.05), Vector3(side * 0.40, 0.69, -2.101), head)
		_box("Indicator", Vector3(0.08, 0.05, 0.04), Vector3(side * 0.635, 0.63, -2.095), amber)
	_box("Grille", Vector3(0.62, 0.20, 0.05), Vector3(0, 0.56, -2.108), trim)
	for i in 2:
		_box("GrilleSlat", Vector3(0.56, 0.025, 0.035), Vector3(0, 0.515 + i * 0.075, -2.125), chrome)
	_box("Bumper", Vector3(1.30, 0.20, 0.22), Vector3(0, 0.38, -2.00), trim)
	_box("BumperAccent", Vector3(1.20, 0.025, 0.02), Vector3(0, 0.47, -2.10), _paint_material(accent_color))

	# Four-lamp pod on the leading edge of the bonnet.
	_box("LampBar", Vector3(1.26, 0.05, 0.06), Vector3(0, 0.80, -2.03), carbon)
	for i in 4:
		var x := -0.51 + i * 0.34
		_cylinder("LampBezel", 0.075, 0.06, Vector3(x, 0.80, -2.06), carbon, Vector3(90, 0, 0))
		_cylinder("LampRing", 0.062, 0.075, Vector3(x, 0.80, -2.09), chrome, Vector3(90, 0, 0))
		_cylinder("Lamp", 0.052, 0.09, Vector3(x, 0.80, -2.11), head, Vector3(90, 0, 0))
	# Bonnet vents and pins.
	for side in [-1.0, 1.0]:
		_box("HoodVent", Vector3(0.26, 0.015, 0.12), Vector3(side * 0.42, 0.905, -1.30), trim)
		_cylinder("HoodPin", 0.02, 0.03, Vector3(side * 0.58, 0.902, -1.86), chrome, Vector3.ZERO)


# --------------------------------------------------------------------- sides ---

func _build_sides(trim: Material, cladding: Material, accent: Material,
		chrome: Material) -> void:
	for side in [-1.0, 1.0]:
		var sx: float = side
		_box("Sill", Vector3(0.05, 0.13, 1.86), Vector3(sx * 0.845, 0.27, 0.0), cladding)
		_box("SillAccent", Vector3(0.014, 0.028, 1.80), Vector3(sx * 0.868, 0.315, 0.0), accent)
		_box("DoorHandle", Vector3(0.03, 0.035, 0.15), Vector3(sx * 0.928, 0.90, -0.16), trim)
		_box("MirrorArm", Vector3(0.11, 0.025, 0.03), Vector3(sx * 0.90, 1.01, -0.56), trim)
		_box("Mirror", Vector3(0.05, 0.10, 0.15), Vector3(sx * 0.972, 1.02, -0.52), trim)
		_box("MirrorFace", Vector3(0.008, 0.08, 0.12), Vector3(sx * 0.995, 1.02, -0.52), chrome)
		_box("MudFlapFront", Vector3(0.26, 0.24, 0.02), Vector3(sx * 0.84, 0.25, -0.86), cladding)
		_box("MudFlapRear", Vector3(0.26, 0.24, 0.02), Vector3(sx * 0.84, 0.25, 1.72), cladding)


func _build_roundels(accent: Material) -> void:
	for side in [-1.0, 1.0]:
		var sx: float = side
		var disc := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.20
		cyl.bottom_radius = 0.20
		cyl.height = 0.012
		cyl.radial_segments = 28
		disc.mesh = cyl
		disc.material_override = _paint_material(Color("#f7fafc"))
		disc.rotation_degrees = Vector3(0, 0, 90)
		disc.position = Vector3(sx * 0.918, 0.74, 0.02)
		add_child(disc)
		_decal("07", Vector3(sx * 0.926, 0.72, 0.02), Vector3(0, 90 * sx, 0), accent_color, 130)



# ---------------------------------------------------------------------- tail ---

func _build_tail(trim: Material, carbon: Material, chrome: Material,
		tail: Material) -> void:
	for side in [-1.0, 1.0]:
		_box("TaillightBezel", Vector3(0.30, 0.15, 0.04), Vector3(side * 0.46, 0.86, 2.11), trim)
		_box("Taillight", Vector3(0.12, 0.09, 0.05), Vector3(side * 0.565, 0.86, 2.12), tail)
		_box("Taillight2", Vector3(0.10, 0.09, 0.05), Vector3(side * 0.415, 0.86, 2.12), tail)
	_box("RearBumper", Vector3(1.22, 0.13, 0.08), Vector3(0, 0.41, 2.08), trim)
	_box("SpoilerLip", Vector3(1.10, 0.035, 0.10), Vector3(0, 0.96, 1.98), _paint_material(body_color))
	_box("Plate", Vector3(0.40, 0.11, 0.02), Vector3(0, 0.56, 2.175), chrome)
	_box("HatchHandle", Vector3(0.22, 0.03, 0.03), Vector3(0, 0.94, 2.10), chrome)

	# Wing: sits on the hatch, body-coloured blade with accent endplates.
	for side in [-1.0, 1.0]:
		_box("WingPlate", Vector3(0.025, 0.15, 0.28), Vector3(side * 0.72, 1.18, 1.70),
			_paint_material(accent_color))
		_box("WingStrut", Vector3(0.05, 0.15, 0.06), Vector3(side * 0.48, 1.06, 1.72), carbon)
	_box("WingBlade", Vector3(1.48, 0.035, 0.28), Vector3(0, 1.22, 1.70), _paint_material(body_color))
	_box("Gurney", Vector3(1.42, 0.045, 0.015), Vector3(0, 1.25, 1.83), carbon)

	box_diffuser(trim)

	_cylinder("Exhaust", 0.07, 0.26, Vector3(0.50, 0.30, 2.12), chrome, Vector3(90, 0, 0))
	_cylinder("ExhaustTip", 0.055, 0.09, Vector3(0.50, 0.30, 2.24), carbon, Vector3(90, 0, 0))


func box_diffuser(trim: Material) -> void:
	_box("Diffuser", Vector3(1.14, 0.09, 0.16), Vector3(0, 0.24, 2.00), trim)
	for i in 4:
		_box("DiffuserFin", Vector3(0.022, 0.08, 0.14), Vector3(-0.36 + i * 0.24, 0.25, 2.02), trim)


func _build_roof(trim: Material) -> void:
	# Roof scoop: body-coloured wedge with a dark intake mouth.
	var scoop := MeshInstance3D.new()
	var scoop_mesh := BoxMesh.new()
	scoop_mesh.size = Vector3(0.46, 0.09, 0.28)
	scoop.mesh = scoop_mesh
	scoop.material_override = _paint
	scoop.position = Vector3(0, 1.362, -0.18)
	scoop.rotation_degrees = Vector3(-6, 0, 0)
	add_child(scoop)
	_box("ScoopMouth", Vector3(0.38, 0.055, 0.02), Vector3(0, 1.347, -0.31), trim)
	_cylinder("Antenna", 0.007, 0.30, Vector3(-0.30, 1.49, 0.46), trim, Vector3(0, 0, 8))


# -------------------------------------------------------------------- wheels ---

func _wheel(origin: Vector3, node_name: String, rubber: Material, rim: Material,
		chrome: Material, disc: Material) -> Node3D:
	var root := Node3D.new()
	root.name = node_name
	root.position = origin
	add_child(root)

	# The wheel face has to point away from the car on both sides.
	var out := -1.0 if origin.x < 0.0 else 1.0

	_cylinder_child(root, "Tyre", WHEEL_RADIUS, WHEEL_WIDTH, 0.0, rubber, 26)

	# The tyre's own cap forms the sidewall; a torus here would be a fat donut
	# that wraps over the rim face and hides it.
	var face := out * (WHEEL_WIDTH * 0.5)
	_cylinder_child(root, "RimFace", WHEEL_RADIUS * 0.68, 0.016, face + out * 0.002, rim, 24, true)
	_cylinder_child(root, "RimLip", WHEEL_RADIUS * 0.685, 0.018, face + out * 0.008, chrome, 24, true)

	for i in 6:
		var spoke := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = Vector3(0.028, WHEEL_RADIUS * 0.50, 0.078)
		spoke.mesh = mesh
		spoke.material_override = rim
		var angle := TAU * float(i) / 6.0
		spoke.position = Vector3(face + out * 0.014, cos(angle) * WHEEL_RADIUS * 0.28,
			sin(angle) * WHEEL_RADIUS * 0.28)
		spoke.rotation = Vector3(angle, 0.0, 0.0)
		root.add_child(spoke)

	_cylinder_child(root, "Hub", 0.058, 0.045, face + out * 0.02, chrome, 12, true)
	_cylinder_child(root, "BrakeDisc", WHEEL_RADIUS * 0.54, 0.018, 0.0, disc, 20, true)

	# Caliper sits on the body, not the spinning wheel.
	var caliper := MeshInstance3D.new()
	var cal_mesh := BoxMesh.new()
	cal_mesh.size = Vector3(0.06, 0.15, 0.08)
	caliper.mesh = cal_mesh
	caliper.material_override = _plain(Color("#b8340c"), 0.2, 0.55)
	caliper.position = origin + Vector3(0.0, 0.20, -0.10)
	add_child(caliper)
	return root


func _cylinder_child(parent: Node3D, node_name: String, radius: float, height: float,
		offset_x: float, material: Material, segments: int, face_out := false) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = segments
	mesh.rings = 1
	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = mesh
	instance.material_override = material
	instance.rotation_degrees = Vector3(0, 0, 90)
	instance.position = Vector3(offset_x if face_out else 0.0, 0.0, 0.0)
	parent.add_child(instance)
	return instance


# ------------------------------------------------------------------- helpers ---

func _box(node_name: String, box_size: Vector3, at: Vector3, material: Material) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = box_size
	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = mesh
	instance.position = at
	instance.material_override = material
	add_child(instance)
	return instance


func _cylinder(node_name: String, radius: float, height: float, at: Vector3,
		material: Material, rotation: Vector3) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = 18
	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = mesh
	instance.position = at
	instance.rotation_degrees = rotation
	instance.material_override = material
	add_child(instance)
	return instance


func _decal(text: String, at: Vector3, rotation: Vector3, color: Color,
		size: int = 150) -> void:
	var label := Label3D.new()
	label.name = "Decal"
	label.text = text
	label.font = ThemeManager.font_display
	label.font_size = size
	label.pixel_size = 0.0026
	label.modulate = color
	label.outline_size = 0
	label.position = at
	label.rotation_degrees = rotation
	label.shaded = false
	add_child(label)


func _plain(color: Color, metallic: float, roughness: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.metallic = metallic
	mat.roughness = roughness
	return mat


## Procedural paint: the clearcoat sheen plus mud splatter live in the shader,
## so grime creeps in as noise instead of tinting the whole body flat.
func _paint_material(color: Color) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = PAINT_SHADER
	mat.set_shader_parameter("paint_color", color)
	mat.set_shader_parameter("paint_metallic", 0.32)
	mat.set_shader_parameter("paint_roughness", 0.26)
	mat.set_shader_parameter("mud_amount", 0.0)
	return mat


func _glass_material(color: Color) -> StandardMaterial3D:
	var mat := _plain(color, 0.28, 0.08)
	mat.clearcoat_enabled = true
	mat.clearcoat = 1.0
	mat.clearcoat_roughness = 0.03
	mat.rim_enabled = true
	mat.rim = 0.35
	mat.rim_tint = 0.6
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return mat


func _emissive(color: Color, energy: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = energy
	return mat


func set_body_color(color: Color) -> void:
	body_color = color
	if _paint != null:
		_paint.set_shader_parameter("paint_color", color)


## Stage grime: the paint progressively picks up mud over a run.
func apply_grime(amount: float) -> void:
	if _paint == null:
		return
	_paint.set_shader_parameter("mud_amount", clampf(amount, 0.0, 1.0))
