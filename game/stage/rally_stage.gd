extends Node3D
## RALLY WORLD — Stage 01 "Nordic Pine Forest".
##
## Generated at load: a 620 m heightfield, a gravel road carved into it, forest,
## roadside furniture, gates and a timing loop. Pacenotes come from the road's
## curvature and are called a fixed *time* before the corner (EARLY/NORMAL/LATE),
## so the warning always lands about two seconds ahead regardless of speed.
##
##   R  respawn at the last split
##   ESC  pause (resume / retry / assists / menu)

const TERRAIN_SIZE := 620.0
const TERRAIN_CELLS := 232
const CELL := TERRAIN_SIZE / TERRAIN_CELLS
const SAMPLE_STEP := 4.0
const ROAD_HALF_WIDTH := 3.6
const START_SAMPLE := 6

const BIOMES := [
	{   # 0 — Nordic pine forest, wet autumn
		"ground": Color("#333d2c"), "ground_alt": Color("#4d5738"),
		"road": Color("#7a766c"), "verge": Color("#55514a"),
		"foliage_a": Color("#22341f"), "foliage_b": Color("#2e4526"),
		"foliage_c": Color("#3c5430"), "birch": Color("#8fa05a"),
		"trunk": Color("#2b231c"), "rock": Color("#4c5049"), "straw": Color("#b39a5c"),
		"fog": Color("#93a8ad"), "fog_density": 0.0013,
		"sky_top": Color("#20374f"), "sky_horizon": Color("#a9bcc0"),
		"sun": Color("#ffecd0"), "sun_energy": 2.0,
		"group": "mud",
	},
	{   # 1 — sun-baked canyon
		"ground": Color("#8f5f3c"), "ground_alt": Color("#b08050"),
		"road": Color("#a08a6a"), "verge": Color("#8a7355"),
		"foliage_a": Color("#4d5a31"), "foliage_b": Color("#5f6b3a"),
		"foliage_c": Color("#737f45"), "birch": Color("#9aa05a"),
		"trunk": Color("#4a3524"), "rock": Color("#8d6d4c"), "straw": Color("#c9a860"),
		"fog": Color("#d6a878"), "fog_density": 0.0016,
		"sky_top": Color("#356591"), "sky_horizon": Color("#e8c39a"),
		"sun": Color("#fff0d2"), "sun_energy": 1.7,
		"group": "gravel",
	},
	{   # 2 — alpine snow
		"ground": Color("#c8d4e2"), "ground_alt": Color("#eef4fa"),
		"road": Color("#8b96a4"), "verge": Color("#a7b2be"),
		"foliage_a": Color("#2b3f42"), "foliage_b": Color("#365054"),
		"foliage_c": Color("#416166"), "birch": Color("#7e8d7a"),
		"trunk": Color("#2a2f31"), "rock": Color("#7d8894"), "straw": Color("#cbbd94"),
		"fog": Color("#dbe6ef"), "fog_density": 0.0032,
		"sky_top": Color("#54789e"), "sky_horizon": Color("#e3edf6"),
		"sun": Color("#eaf3ff"), "sun_energy": 1.15,
		"group": "snow",
	},
]

@onready var terrain: MeshInstance3D = $Terrain
@onready var road_mesh: MeshInstance3D = $Road
@onready var props: Node3D = $Props
@onready var gates: Node3D = $Gates
@onready var terrain_body: StaticBody3D = $TerrainBody
@onready var terrain_shape: CollisionShape3D = $TerrainBody/CollisionShape3D
@onready var sun: DirectionalLight3D = $Sun
@onready var world_env: WorldEnvironment = $WorldEnvironment
@onready var car: RallyCar = $Car
@onready var chase_camera: Camera3D = $ChaseCamera
@onready var hud: Control = $HUDLayer/RallyHUD

var _stage: Dictionary
var _biome: Dictionary
var _curve: Curve3D
var _points := PackedVector3Array()
var _heights := PackedFloat32Array()
var _notes: Array[Dictionary] = []
var _note_cursor := 0
var _sample_index := START_SAMPLE
var _respawn_index := START_SAMPLE
var _progress := 0.0
var _time := 0.0
var _running := false
var _finished := false
var _sector := 0
var _sector_times: Array[float] = []
var _top_speed := 0.0
var _countdown := 1.2
var _camera_shake := 0.0
var _clock := 0.0
var _flashes: Array[MeshInstance3D] = []
var _flash_until: Array[float] = []
var _flash_timer := 0.7


func _ready() -> void:
	_stage = Rally.get_stage()
	_biome = BIOMES[clampi(int(_stage["biome"]), 0, BIOMES.size() - 1)]

	_build_curve()
	_build_terrain()
	_build_road()
	_build_pacenotes()
	_build_forest()
	_build_props()
	_build_gates()
	_apply_environment()

	_sample_index = START_SAMPLE
	_respawn_index = START_SAMPLE
	_place_car()
	hud.reset_stage()
	hud.set_stage_info(_stage["name"], Rally.selected_stage, Rally.get_stage_count())
	hud.stage_restart_requested.connect(_restart)
	hud.next_stage_requested.connect(_restart)
	car.landed.connect(_on_landed)
	chase_camera.global_position = car.global_position + Vector3(0, 4.0, 9.0)


# ------------------------------------------------------------------- road -----

## Lays out a fresh road for this stage from its seed: a wandering heading that
## is steered back towards the middle before it reaches the terrain edge, with
## its own elevation profile. Every stage therefore corners differently.
func _build_curve() -> void:
	_curve = Curve3D.new()
	_curve.bake_interval = SAMPLE_STEP

	var rng := RandomNumberGenerator.new()
	rng.seed = int(_stage.get("seed", 11))
	var target_m := float(_stage.get("length_m", 560.0))
	var count := 11
	var spacing := target_m / float(count - 1)

	var pos := Vector2(0.0, 246.0)
	var heading := -PI * 0.5 + rng.randf_range(-0.3, 0.3)
	var drift := rng.randf_range(-0.15, 0.15)
	var points: Array[Vector2] = [pos]
	for i in range(1, count):
		heading += rng.randf_range(-0.52, 0.52) + drift
		# Close to the edge, bend the heading back towards the middle.
		var edge := clampf((pos.length() - 140.0) / 60.0, 0.0, 1.0)
		if edge > 0.0:
			var inward := -pos.normalized()
			heading = lerp_angle(heading, atan2(inward.y, inward.x), edge * 0.7)
		pos += Vector2(cos(heading), sin(heading)) * spacing
		points.append(pos)

	var elev := rng.randf_range(5.0, 11.0)
	var phase := rng.randf() * TAU
	for i in points.size():
		var t := float(i) / float(points.size() - 1)
		var p := points[i]
		var y := elev * sin(t * PI * 2.1 + phase) + 2.6 * sin(t * PI * 5.3 + phase * 0.6) - 3.0
		_curve.add_point(Vector3(p.x, y, p.y))

	var length := _curve.get_baked_length()
	var total := int(length / SAMPLE_STEP)
	_points.resize(total)
	for i in total:
		_points[i] = _curve.sample_baked(float(i) * SAMPLE_STEP)


## Cross-section of the running surface: gravel verge, then road, with darker
## wheel ruts. Vertex colours carry the variation so no textures are needed.
const COLUMNS := [-4.5, -4.05, -3.35, -2.6, -1.7, -0.95, 0.0, 0.95, 1.7, 2.6, 3.35, 4.05, 4.5]
## The running surface is flat: the road is a thin skin 1.4 cm over the terrain
## collision, so the tyres sit in it instead of sinking through a floating slab.
const COLUMN_LIFT := [0.012, 0.026, 0.032, 0.032, 0.032, 0.032, 0.032, 0.032, 0.032, 0.032, 0.032, 0.026, 0.012]
const COLUMN_TINT := [0.40, 0.52, 0.74, 0.94, 1.0, 0.84, 0.98, 0.84, 1.0, 0.94, 0.74, 0.52, 0.40]


func _build_road() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var base: Color = _biome["road"]
	var verge: Color = _biome["verge"]

	for i in _points.size() - 1:
		var a := _points[i]
		var b := _points[i + 1]
		var dir := (b - a).normalized()
		var right := dir.cross(Vector3.UP).normalized()

		var row_a: Array[Vector3] = []
		var row_b: Array[Vector3] = []
		for c in COLUMNS.size():
			var offset: float = COLUMNS[c]
			row_a.append(a + right * offset + Vector3.UP * COLUMN_LIFT[c])
			row_b.append(b + right * offset + Vector3.UP * COLUMN_LIFT[c])

		for c in COLUMNS.size() - 1:
			var tint := float(COLUMN_TINT[c])
			var mid := (tint + float(COLUMN_TINT[c + 1])) * 0.5
			var color := (verge if c <= 1 or c >= COLUMNS.size() - 3 else base)
			color = color * Color(mid, mid, mid)
			color.a = 1.0
			color = color.srgb_to_linear()
			_road_quad(st, row_a[c], row_a[c + 1], row_b[c + 1], row_b[c], color)

	var material := StandardMaterial3D.new()
	material.albedo_color = Color.WHITE
	material.vertex_color_use_as_albedo = true
	material.roughness = 0.97
	material.albedo_texture = _detail_texture(0.3, 0.42, 1.0)
	material.uv1_triplanar = true
	material.uv1_scale = Vector3(0.75, 0.75, 0.75)
	material.normal_enabled = true
	material.normal_texture = _detail_normal(0.35, 0.7)
	material.normal_scale = 0.7
	var mesh := st.commit()
	mesh.surface_set_material(0, material)
	road_mesh.mesh = mesh


func _road_quad(st: SurfaceTool, a_l: Vector3, a_r: Vector3, b_r: Vector3, b_l: Vector3,
		color: Color) -> void:
	_road_tri(st, a_l, a_r, b_r, color)
	_road_tri(st, a_l, b_r, b_l, color)


## Adds an upward-facing triangle (Godot front faces are clockwise).
func _road_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, color: Color) -> void:
	if (b - a).cross(c - a).y > 0.0:
		var swap := b
		b = c
		c = swap
	for vertex in [a, b, c]:
		st.set_normal(Vector3.UP)
		st.set_color(color)
		st.add_vertex(vertex)


# ---------------------------------------------------------------- terrain -----

func _build_terrain() -> void:
	var width := TERRAIN_CELLS + 1
	_heights.resize(width * width)

	var noise := FastNoiseLite.new()
	noise.seed = 1985
	noise.frequency = 0.0062
	noise.fractal_octaves = 4
	noise.fractal_gain = 0.45

	var half := TERRAIN_SIZE * 0.5
	for iz in width:
		for ix in width:
			var x := -half + ix * CELL
			var z := -half + iz * CELL
			var h := noise.get_noise_2d(x, z) * 17.0
			h += sin(x * 0.0064) * 4.2 + cos(z * 0.0048) * 3.6
			h += noise.get_noise_2d(x * 4.3 + 311.0, z * 4.3 - 97.0) * 2.4
			_heights[iz * width + ix] = h

	# Flatten a corridor along the road. The nearest sample wins, applied once:
	# overlapping stamps in sequence let later, looser samples undo the cut.
	var flat_w := ROAD_HALF_WIDTH + 3.7
	var blend_w := ROAD_HALF_WIDTH + 24.0
	var count := width * width
	var weights := PackedFloat32Array()
	var targets := PackedFloat32Array()
	var road_dist := PackedFloat32Array()
	weights.resize(count)
	targets.resize(count)
	road_dist.resize(count)
	road_dist.fill(INF)
	# Each vertex is projected onto the nearest road *segment* and takes the
	# interpolated height there. Using the nearest sample's height instead puts
	# the terrain above the road skin wherever the road climbs between samples.
	for i in _points.size() - 1:
		var a := _points[i]
		var b := _points[i + 1]
		var ab := Vector2(b.x - a.x, b.z - a.z)
		var len2 := ab.length_squared()
		if len2 < 0.0001:
			continue
		var ix0 := int((minf(a.x, b.x) - blend_w + half) / CELL)
		var ix1 := int((maxf(a.x, b.x) + blend_w + half) / CELL)
		var iz0 := int((minf(a.z, b.z) - blend_w + half) / CELL)
		var iz1 := int((maxf(a.z, b.z) + blend_w + half) / CELL)
		for iz in range(maxi(iz0, 0), mini(iz1, width - 1) + 1):
			for ix in range(maxi(ix0, 0), mini(ix1, width - 1) + 1):
				var vx := -half + ix * CELL
				var vz := -half + iz * CELL
				var t := clampf((Vector2(vx - a.x, vz - a.z).dot(ab)) / len2, 0.0, 1.0)
				var dist := Vector2(vx - (a.x + ab.x * t), vz - (a.z + ab.y * t)).length()
				if dist > blend_w:
					continue
				var w := 1.0 if dist <= flat_w else 1.0 - smoothstep(flat_w, blend_w, dist)
				var idx := iz * width + ix
				# Closest segment wins, so a road doubling back on itself cannot
				# stamp a neighbouring branch's height onto this one.
				if dist < road_dist[idx]:
					road_dist[idx] = dist
					weights[idx] = w
					# Terrain collision sits just under the road skin.
					targets[idx] = lerpf(a.y, b.y, t)
	for i in count:
		if weights[i] > 0.0:
			_heights[i] = lerpf(_heights[i], targets[i], weights[i])
			# Shallow drainage swale beyond the shoulder, like a graded forest road.
			# Deep and close to the edge, it reads as a trench the car falls into.
			var d := road_dist[i]
			if d > flat_w - 0.4 and d < flat_w + 6.0:
				var dip := 0.15 * exp(-pow((d - flat_w - 1.8) / 1.8, 2.0))
				_heights[i] -= dip * (1.0 - weights[i] * 0.2)

	_build_terrain_mesh(width)
	terrain_shape.shape = terrain.mesh.create_trimesh_shape()
	terrain_body.add_to_group(str(_biome["group"]))
	terrain_body.add_to_group("ground")


func _build_terrain_mesh(width: int) -> void:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	verts.resize(width * width)
	normals.resize(width * width)
	colors.resize(width * width)

	var half := TERRAIN_SIZE * 0.5
	var tint := FastNoiseLite.new()
	tint.seed = 31
	tint.frequency = 0.02
	var patch := FastNoiseLite.new()
	patch.seed = 902
	patch.frequency = 0.006

	for iz in width:
		for ix in width:
			var idx := iz * width + ix
			var x := -half + ix * CELL
			var z := -half + iz * CELL
			var h := _heights[idx]
			verts[idx] = Vector3(x, h, z)

			var hl := _heights[iz * width + maxi(ix - 1, 0)]
			var hr := _heights[iz * width + mini(ix + 1, width - 1)]
			var hu := _heights[maxi(iz - 1, 0) * width + ix]
			var hd := _heights[mini(iz + 1, width - 1) * width + ix]
			normals[idx] = Vector3(hl - hr, 2.0 * CELL, hu - hd).normalized()

			var fine := clampf(tint.get_noise_2d(x, z) * 0.5 + 0.5, 0.0, 1.0)
			var broad := clampf(patch.get_noise_2d(x, z) * 0.5 + 0.5, 0.0, 1.0)
			var color: Color = _biome["ground"].lerp(_biome["ground_alt"], broad * 0.8 + fine * 0.2)
			if normals[idx].y < 0.86:
				color = color.darkened(0.38).lerp(_biome["rock"], 0.35)
			colors[idx] = color.srgb_to_linear()

	for iz in TERRAIN_CELLS:
		for ix in TERRAIN_CELLS:
			var a := iz * width + ix
			indices.append(a)
			indices.append(a + 1)
			indices.append(a + width)
			indices.append(a + 1)
			indices.append(a + width + 1)
			indices.append(a + width)

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices

	var material := StandardMaterial3D.new()
	material.albedo_color = Color.WHITE
	material.vertex_color_use_as_albedo = true
	material.albedo_texture = _detail_texture(0.09, 0.45, 1.0)
	material.uv1_triplanar = true
	material.uv1_scale = Vector3(0.42, 0.42, 0.42)
	material.roughness = 0.97
	material.normal_enabled = true
	material.normal_texture = _detail_normal(0.11, 0.9)
	material.normal_scale = 0.85
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, material)
	terrain.mesh = mesh


## Procedural grain for terrain and gravel. Keeps the project bitmap-free.
func _detail_normal(frequency: float, strength: float) -> NoiseTexture2D:
	var noise := FastNoiseLite.new()
	noise.seed = 5
	noise.frequency = frequency
	noise.fractal_octaves = 4

	var tex := NoiseTexture2D.new()
	tex.noise = noise
	tex.width = 256
	tex.height = 256
	tex.seamless = true
	tex.as_normal_map = true
	tex.bump_strength = strength
	tex.generate_mipmaps = true
	return tex


func _detail_texture(frequency: float, low: float, high: float) -> NoiseTexture2D:
	var noise := FastNoiseLite.new()
	noise.seed = 12
	noise.frequency = frequency
	noise.fractal_octaves = 5
	noise.fractal_gain = 0.5

	var ramp := Gradient.new()
	ramp.set_color(0, Color(low, low, low))
	ramp.set_color(1, Color(high, high, high))

	var tex := NoiseTexture2D.new()
	tex.noise = noise
	tex.width = 256
	tex.height = 256
	tex.seamless = true
	tex.generate_mipmaps = true
	tex.color_ramp = ramp
	return tex


func height_at(x: float, z: float) -> float:
	var width := TERRAIN_CELLS + 1
	var half := TERRAIN_SIZE * 0.5
	var fx := clampf((x + half) / CELL, 0.0, TERRAIN_CELLS - 0.001)
	var fz := clampf((z + half) / CELL, 0.0, TERRAIN_CELLS - 0.001)
	var ix := int(fx)
	var iz := int(fz)
	var tx := fx - ix
	var tz := fz - iz
	var h00 := _heights[iz * width + ix]
	var h10 := _heights[iz * width + ix + 1]
	var h01 := _heights[(iz + 1) * width + ix]
	var h11 := _heights[(iz + 1) * width + ix + 1]
	return lerpf(lerpf(h00, h10, tx), lerpf(h01, h11, tx), tz)


# ---------------------------------------------------------------- forest ------

## Three conifer species plus birch, each built from a trunk and 2-3 stacked
## cone tiers in one MultiMesh per part. Layered silhouettes and per-instance
## colour/scale variation read far more like a real forest than a single cone.
func _build_forest() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7717
	var half := TERRAIN_SIZE * 0.5 - 10.0

	var species := [
		{   # tall spruce
			"count": 470, "scale": [0.85, 1.5],
			"trunk": [0.15, 0.11, 4.2], "tint": _biome["foliage_a"],
			"tiers": [[2.45, 5.4, 1.5], [1.95, 4.8, 3.7], [1.45, 4.0, 5.9], [0.9, 3.3, 7.9]],
		},
		{   # broad pine
			"count": 360, "scale": [0.9, 1.6],
			"trunk": [0.19, 0.13, 6.0], "tint": _biome["foliage_b"],
			"tiers": [[2.95, 4.6, 4.8], [2.2, 3.9, 7.0], [1.4, 3.2, 8.8]],
		},
		{   # young pine / understorey
			"count": 220, "scale": [0.5, 0.95],
			"trunk": [0.11, 0.08, 2.2], "tint": _biome["foliage_c"],
			"tiers": [[1.4, 3.1, 1.1], [0.95, 2.4, 2.9]],
		},
	]

	var trunk_transforms: Array = []
	var trunk_colors: Array = []
	var part_transforms: Array = []
	var part_colors: Array = []
	var part_meshes: Array = []

	for s in species.size():
		var spec: Dictionary = species[s]
		part_transforms.append([])
		part_colors.append([])
		trunk_transforms.append([])
		trunk_colors.append([])
		for tier in spec["tiers"].size():
			part_transforms.append([])
			part_colors.append([])
		var trunk_data: Array = spec["trunk"]
		var trunk_mesh := CylinderMesh.new()
		trunk_mesh.bottom_radius = trunk_data[0]
		trunk_mesh.top_radius = trunk_data[1]
		trunk_mesh.height = trunk_data[2]
		trunk_mesh.radial_segments = 6
		trunk_mesh.rings = 1
		part_meshes.append(trunk_mesh)
		for tier in spec["tiers"]:
			var cone := CylinderMesh.new()
			cone.top_radius = 0.0
			cone.bottom_radius = float(tier[0])
			cone.height = float(tier[1])
			cone.radial_segments = 12
			cone.rings = 1
			# Open skirts: a capped cone shows a flat disc from above.
			cone.cap_top = false
			cone.cap_bottom = false
			part_meshes.append(cone)

	# Place every tree once and append its transforms to all of the species'
	# parts, so one species renders from trunk + tier meshes in sync.
	var base_index := 0
	for s in species.size():
		var spec: Dictionary = species[s]
		var placed := 0
		var attempts := 0
		var tint: Color = spec["tint"]
		var part_start := base_index
		while placed < int(spec["count"]) and attempts < int(spec["count"]) * 8:
			attempts += 1
			var x := rng.randf_range(-half, half)
			var z := rng.randf_range(-half, half)
			if _distance_to_road(x, z) < 18.0:
				continue
			placed += 1
			var y := height_at(x, z)
			var scale := rng.randf_range(float(spec["scale"][0]), float(spec["scale"][1]))
			# Keep the corridor readable: trees near the road stay smaller.
			var to_road := _distance_to_road(x, z)
			if to_road < 32.0:
				scale *= lerpf(0.72, 1.0, (to_road - 18.0) / 14.0)
			var squash := rng.randf_range(0.9, 1.12)
			var yaw := rng.randf() * TAU
			# A little lean keeps the plantation from looking stamped out.
			var lean := Basis(Vector3.RIGHT, rng.randf_range(-0.045, 0.045)) * Basis(
				Vector3.BACK, rng.randf_range(-0.045, 0.045))
			var basis := (Basis(Vector3.UP, yaw) * lean).scaled(
				Vector3(scale * squash, scale, scale * squash))
			var shade := rng.randf_range(0.82, 1.12)
			var tint_color := Color(tint.r * shade, tint.g * shade, tint.b * shade)
			var trunk_data: Array = spec["trunk"]
			var origin := Vector3(x, y - 0.15, z)
			trunk_transforms[s].append(Transform3D(basis, origin + Vector3.UP * float(trunk_data[2]) * 0.5 * scale))
			trunk_colors[s].append(Color(0.95, 0.95, 0.95))

			var tier_offset := 1
			for tier in spec["tiers"]:
				var idx := part_start + tier_offset
				var height := float(tier[1])
				var offset_y := float(tier[2]) + height * 0.5
				part_transforms[idx].append(Transform3D(basis, origin + Vector3.UP * offset_y * scale))
				# Lower skirts read darker, crown catches the light.
				var depth := 0.72 + 0.14 * (tier_offset - 1)
				part_colors[idx].append(Color(tint_color.r * depth, tint_color.g * depth,
					tint_color.b * depth))
				tier_offset += 1

		base_index = part_start + 1 + spec["tiers"].size()

	# Trunks are per-species, so each one keeps its own proportions.
	var trunk_mat := StandardMaterial3D.new()
	trunk_mat.albedo_color = _biome["trunk"]
	trunk_mat.roughness = 0.95
	var trunk_index := 0
	for s in species.size():
		var trunk_instance := _multimesh(part_meshes[trunk_index], trunk_transforms[s],
			trunk_colors[s], "Trunks%d" % s)
		trunk_instance.material_override = trunk_mat
		trunk_index += 1 + int(species[s]["tiers"].size())

	# Foliage: one material, per-instance tint. Depth-tinted from below so the
	# undersides of the canopies stay dark the way real conifers read.
	var leaf_mat := StandardMaterial3D.new()
	leaf_mat.albedo_color = Color.WHITE
	leaf_mat.vertex_color_use_as_albedo = true
	leaf_mat.roughness = 0.9
	leaf_mat.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX
	leaf_mat.rim_enabled = true
	leaf_mat.rim = 0.18
	leaf_mat.rim_tint = 0.4

	var mesh_cursor := 1
	for s in species.size():
		var spec: Dictionary = species[s]
		for tier in spec["tiers"].size():
			var transforms: Array = part_transforms[mesh_cursor]
			var colors: Array = part_colors[mesh_cursor]
			var node := _multimesh(part_meshes[mesh_cursor], transforms, colors,
				"Foliage%d" % mesh_cursor)
			node.material_override = leaf_mat
			mesh_cursor += 1

	_build_understorey(rng)
	_build_backdrop(rng)


func _build_understorey(rng: RandomNumberGenerator) -> void:
	var rock := SphereMesh.new()
	rock.radius = 1.0
	rock.height = 1.0
	rock.radial_segments = 7
	rock.rings = 4
	var rock_mat := StandardMaterial3D.new()
	rock_mat.albedo_color = Color.WHITE
	rock_mat.vertex_color_use_as_albedo = true
	rock_mat.roughness = 1.0

	var rock_tr: Array = []
	var rock_co: Array = []
	var half := TERRAIN_SIZE * 0.5 - 8.0
	for i in 220:
		var x := rng.randf_range(-half, half)
		var z := rng.randf_range(-half, half)
		var d := _distance_to_road(x, z)
		if d < 7.5:
			continue
		var size := rng.randf_range(0.3, 1.7) * (0.6 if d < 14.0 else 1.0)
		var y := height_at(x, z)
		var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(
			Vector3(size * rng.randf_range(0.8, 1.5), size * rng.randf_range(0.45, 0.8),
				size * rng.randf_range(0.8, 1.5)))
		rock_tr.append(Transform3D(basis, Vector3(x, y + size * 0.15, z)))
		var shade := rng.randf_range(0.8, 1.15)
		rock_co.append(Color(_biome["rock"].r * shade, _biome["rock"].g * shade,
			_biome["rock"].b * shade))
	var rocks := _multimesh(rock, rock_tr, rock_co, "Rocks")
	rocks.material_override = rock_mat

	# Low scrub tufts close to the road give the verge a sense of scale.
	var tuft := CylinderMesh.new()
	tuft.top_radius = 0.0
	tuft.bottom_radius = 0.28
	tuft.height = 0.55
	tuft.radial_segments = 5
	tuft.rings = 1
	var tuft_tr: Array = []
	var tuft_co: Array = []
	for i in 760:
		var sample := rng.randi_range(4, _points.size() - 5)
		var p := _points[sample]
		var forward := (_points[sample + 1] - p).normalized()
		var right := forward.cross(Vector3.UP).normalized()
		var offset := rng.randf_range(5.2, 11.0) * (1.0 if rng.randf() > 0.5 else -1.0)
		var x := p.x + right.x * offset + rng.randf_range(-1.2, 1.2)
		var z := p.z + right.z * offset + rng.randf_range(-1.2, 1.2)
		var y := height_at(x, z)
		var s := rng.randf_range(0.55, 1.2)
		var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * rng.randf_range(0.6, 1.3), s))
		tuft_tr.append(Transform3D(basis, Vector3(x, y + 0.24 * s, z)))
		var tint: Color = _biome["foliage_c"]
		var shade := rng.randf_range(0.75, 1.1)
		tuft_co.append(Color(tint.r * shade, tint.g * shade, tint.b * shade))
	var tufts := _multimesh(tuft, tuft_tr, tuft_co, "Scrub")
	tufts.material_override = rock_mat


## Dark ridge silhouettes beyond the playable terrain hide the world edge and
## give the stage a valley to sit in.
func _build_backdrop(rng: RandomNumberGenerator) -> void:
	var ridge := CylinderMesh.new()
	ridge.top_radius = 0.0
	ridge.bottom_radius = 1.0
	ridge.height = 1.0
	ridge.radial_segments = 7
	ridge.rings = 1
	var mat := StandardMaterial3D.new()
	mat.albedo_color = _biome["foliage_a"].darkened(0.45).lerp(_biome["fog"], 0.22)
	mat.roughness = 1.0
	var tr: Array = []
	for i in 70:
		var angle := rng.randf() * TAU
		var radius := rng.randf_range(430.0, 700.0)
		var height := rng.randf_range(45.0, 95.0)
		var width := rng.randf_range(40.0, 80.0)
		var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(width, height, width))
		tr.append(Transform3D(basis, Vector3(cos(angle) * radius, height * 0.28 - 10.0,
			sin(angle) * radius)))
	var node := _multimesh(ridge, tr, [], "Ridges")
	node.material_override = mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _multimesh(mesh: Mesh, transforms: Array, colors: Array, node_name: String) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.use_colors = not colors.is_empty()
	mm.instance_count = transforms.size()
	for i in transforms.size():
		mm.set_instance_transform(i, transforms[i])
		if mm.use_colors:
			# Instance colours multiply albedo in linear space.
			mm.set_instance_color(i, (colors[i] as Color).srgb_to_linear())
	var instance := MultiMeshInstance3D.new()
	instance.name = node_name
	instance.multimesh = mm
	props.add_child(instance)
	return instance


func _distance_to_road(x: float, z: float) -> float:
	var best := INF
	for i in range(0, _points.size(), 2):
		var p := _points[i]
		var d := (p.x - x) * (p.x - x) + (p.z - z) * (p.z - z)
		if d < best:
			best = d
	return sqrt(best)


# ----------------------------------------------------------------- props ------

func _build_props() -> void:
	_build_marker_posts()
	_build_tape_and_crowds()
	_build_track_furniture()


## Reflective slalom posts down both verges. Dense enough to strobe past the
## camera at speed, which is what actually sells how fast the car is going.
func _build_marker_posts() -> void:
	var post := BoxMesh.new()
	post.size = Vector3(0.075, 1.02, 0.075)
	var band := BoxMesh.new()
	band.size = Vector3(0.085, 0.13, 0.085)

	var post_mat := StandardMaterial3D.new()
	post_mat.albedo_color = Color("e8e3d8")
	post_mat.roughness = 0.7
	var band_mat := StandardMaterial3D.new()
	band_mat.albedo_color = Color("e2e8ef")
	band_mat.emission_enabled = true
	band_mat.emission = Color("f8fafc")
	band_mat.emission_energy_multiplier = 0.7
	band_mat.roughness = 0.3

	var post_tr: Array = []
	var band_tr: Array = []
	for i in range(2, _points.size() - 3, 3):
		var p := _points[i]
		var forward := (_points[i + 1] - p).normalized()
		var right := forward.cross(Vector3.UP).normalized()
		for side in [-1.0, 1.0]:
			var offset: float = side * (ROAD_HALF_WIDTH + 1.0)
			var x := p.x + right.x * offset
			var z := p.z + right.z * offset
			var y := height_at(x, z)
			var basis := Basis(Vector3.UP, atan2(forward.x, forward.z))
			post_tr.append(Transform3D(basis, Vector3(x, y + 0.5, z)))
			band_tr.append(Transform3D(basis, Vector3(x, y + 0.86, z)))
	var posts := _multimesh(post, post_tr, [], "MarkerPosts")
	posts.material_override = post_mat
	var bands := _multimesh(band, band_tr, [], "MarkerBands")
	bands.material_override = band_mat


## Spectator tape + a low-poly crowd on the outside of the tightest corners,
## with camera flashes firing as the car goes by.
func _build_tape_and_crowds() -> void:
	var tape_st := SurfaceTool.new()
	tape_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tape_mat := StandardMaterial3D.new()
	tape_mat.albedo_color = Color.WHITE
	tape_mat.vertex_color_use_as_albedo = true
	tape_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	tape_mat.roughness = 0.6

	var stake := BoxMesh.new()
	stake.size = Vector3(0.06, 1.15, 0.06)
	var stake_mat := StandardMaterial3D.new()
	stake_mat.albedo_color = Color("3b3f45")
	var stake_tr: Array = []

	var body := CapsuleMesh.new()
	body.radius = 0.17
	body.height = 1.62
	body.radial_segments = 6
	body.rings = 2
	var crowd_mat := StandardMaterial3D.new()
	crowd_mat.albedo_color = Color.WHITE
	crowd_mat.vertex_color_use_as_albedo = true
	crowd_mat.roughness = 0.9
	var crowd_tr: Array = []
	var crowd_co: Array = []
	var wardrobe := [
		Color("b4532f"), Color("2f4a6b"), Color("c8b04a"),
		Color("5b6b45"), Color("a8a29a"), Color("7a2f3a"),
	]

	var hint := MeshInstance3D.new()
	hint.name = "Flash"
	var hint_mesh := SphereMesh.new()
	hint_mesh.radius = 0.16
	hint_mesh.height = 0.32
	hint_mesh.radial_segments = 6
	hint_mesh.rings = 3
	var flash_mat := StandardMaterial3D.new()
	flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flash_mat.albedo_color = Color("fffbe8")
	flash_mat.emission_enabled = true
	flash_mat.emission = Color("fff6d8")
	flash_mat.emission_energy_multiplier = 8.0
	hint_mesh.material = flash_mat
	hint.mesh = hint_mesh

	# Cut the tape on the sharpest corners of the stage.
	var sections: Array[int] = []
	for note in _notes:
		if int(note["severity"]) >= 4:
			sections.append(int(note["index"]))
	if sections.is_empty():
		sections = [int(_points.size() * 0.3), int(_points.size() * 0.62)]

	var rng := RandomNumberGenerator.new()
	rng.seed = 660
	for s in mini(sections.size(), 6):
		var centre := sections[s]
		var start := clampi(centre - 14, 3, _points.size() - 20)
		var end := clampi(centre + 14, 6, _points.size() - 3)
		var side := -1.0 if s % 2 == 0 else 1.0
		var previous := Vector3.INF
		for i in range(start, end, 2):
			var p := _points[i]
			var forward := (_points[i + 1] - p).normalized()
			var right := forward.cross(Vector3.UP).normalized()
			var offset := side * (ROAD_HALF_WIDTH + 3.2)
			var x := p.x + right.x * offset
			var z := p.z + right.z * offset
			var y := height_at(x, z)
			var top := Vector3(x, y + 1.0, z)
			stake_tr.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU),
				Vector3(x, y + 0.55, z)))
			if previous != Vector3.INF:
				var stripe := Color("e0463c") if (i / 2) % 2 == 0 else Color("efece4")
				_tape_quad(tape_st, previous, top, stripe)
			previous = top

			# Crowd behind the tape, facing the road.
			if i % 6 == 0:
				for c in rng.randi_range(2, 4):
					var back := side * rng.randf_range(1.3, 4.2)
					var cx := x + right.x * back + rng.randf_range(-1.2, 1.2)
					var cz := z + right.z * back + rng.randf_range(-1.2, 1.2)
					var cy := height_at(cx, cz)
					var h := rng.randf_range(0.9, 1.05)
					var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(1.0, h, 1.0))
					crowd_tr.append(Transform3D(basis, Vector3(cx, cy + 0.85 * h, cz)))
					crowd_co.append(wardrobe[rng.randi() % wardrobe.size()])
					if rng.randf() < 0.28:
						var flash := hint.duplicate() as MeshInstance3D
						flash.position = Vector3(cx, cy + 1.75 * h, cz)
						flash.visible = false
						props.add_child(flash)
						_flashes.append(flash)
						_flash_until.append(0.0)

	var tape_mesh := tape_st.commit()
	tape_mesh.surface_set_material(0, tape_mat)
	var tape := MeshInstance3D.new()
	tape.name = "SpectatorTape"
	tape.mesh = tape_mesh
	props.add_child(tape)

	var stakes := _multimesh(stake, stake_tr, [], "TapeStakes")
	stakes.material_override = stake_mat
	var crowd := _multimesh(body, crowd_tr, crowd_co, "Crowd")
	crowd.material_override = crowd_mat


func _tape_quad(st: SurfaceTool, a: Vector3, b: Vector3, color: Color) -> void:
	var down := Vector3(0, -0.09, 0)
	var ac := color.srgb_to_linear()
	for tri in [[a, a + down, b + down], [a, b + down, b]]:
		for vertex in tri:
			st.set_normal(Vector3.UP)
			st.set_color(ac)
			st.add_vertex(vertex)


## Hay bales, tyre stacks and a fallen log on the outside of the fast corners.
func _build_track_furniture() -> void:
	var hay := BoxMesh.new()
	hay.size = Vector3(1.25, 0.72, 0.78)
	var hay_mat := StandardMaterial3D.new()
	hay_mat.albedo_color = _biome["straw"]
	hay_mat.roughness = 1.0
	var hay_tr: Array = []

	var tyre := CylinderMesh.new()
	tyre.top_radius = 0.36
	tyre.bottom_radius = 0.36
	tyre.height = 0.22
	tyre.radial_segments = 10
	var tyre_mat := StandardMaterial3D.new()
	tyre_mat.albedo_color = Color("14171c")
	tyre_mat.roughness = 0.95
	var tyre_tr: Array = []

	var log_mesh := CylinderMesh.new()
	log_mesh.top_radius = 0.22
	log_mesh.bottom_radius = 0.28
	log_mesh.height = 3.4
	log_mesh.radial_segments = 7
	var log_mat := StandardMaterial3D.new()
	log_mat.albedo_color = _biome["trunk"].lightened(0.12)
	log_mat.roughness = 1.0

	var rng := RandomNumberGenerator.new()
	rng.seed = 313
	var corners: Array[int] = []
	for note in _notes:
		if int(note["severity"]) >= 4:
			corners.append(int(note["index"]))
	if corners.is_empty():
		corners = [int(_points.size() * 0.45)]

	for c in mini(corners.size(), 7):
		var index := clampi(corners[c] + 4, 4, _points.size() - 6)
		var p := _points[index]
		var forward := (_points[index + 1] - p).normalized()
		var right := forward.cross(Vector3.UP).normalized()
		var side := 1.0
		# Outside of the turn: the note's direction tells us which side.
		for note in _notes:
			if int(note["index"]) == corners[c]:
				side = 1.0 if int(note["direction"]) > 0 else -1.0
		var offset := side * (ROAD_HALF_WIDTH + rng.randf_range(2.6, 4.4))
		var x := p.x + right.x * offset
		var z := p.z + right.z * offset
		var y := height_at(x, z)

		if c % 2 == 0:
			var count := rng.randi_range(2, 4)
			for b in count:
				var basis := Basis(Vector3.UP, atan2(forward.x, forward.z) + rng.randf_range(-0.2, 0.2))
				hay_tr.append(Transform3D(basis, Vector3(
					x + forward.x * b * 0.4, y + 0.36 + (b % 2) * 0.74, z + forward.z * b * 0.4)))
		else:
			for stack in rng.randi_range(3, 6):
				var basis := Basis(Vector3.UP, rng.randf() * TAU)
				tyre_tr.append(Transform3D(basis, Vector3(x + rng.randf_range(-0.1, 0.1),
					y + 0.12 + stack * 0.22, z + rng.randf_range(-0.1, 0.1))))

	var hays := _multimesh(hay, hay_tr, [], "HayBales")
	hays.material_override = hay_mat
	var tyres := _multimesh(tyre, tyre_tr, [], "TyreStacks")
	tyres.material_override = tyre_mat

	# One fallen log across the verge, half in the ditch.
	var log_index := int(_points.size() * 0.72)
	var lp := _points[log_index]
	var lf := (_points[log_index + 1] - lp).normalized()
	var lr := lf.cross(Vector3.UP).normalized()
	var log_pos := lp + lr * (ROAD_HALF_WIDTH + 2.2)
	var log := MeshInstance3D.new()
	log.name = "FallenLog"
	log.mesh = log_mesh
	log.material_override = log_mat
	log.position = Vector3(log_pos.x, height_at(log_pos.x, log_pos.z) + 0.24, log_pos.z)
	log.rotation = Vector3(0.0, atan2(lf.x, lf.z), 0.0)
	props.add_child(log)


# ----------------------------------------------------------------- gates ------

func _build_gates() -> void:
	var start := _gate_at(_points[3], _points[6] - _points[3], "START")
	var finish := _gate_at(_points[_points.size() - 2],
		_points[_points.size() - 2] - _points[_points.size() - 8], "FINISH")
	gates.add_child(start)
	gates.add_child(finish)


func _gate_at(point: Vector3, direction: Vector3, text: String) -> Node3D:
	var gate := Node3D.new()
	var forward := Vector3(direction.x, 0.0, direction.z).normalized()
	gate.position = point
	gate.rotation.y = atan2(-forward.x, -forward.z)

	var post_mat := StandardMaterial3D.new()
	post_mat.albedo_color = Color("0f172a")
	post_mat.roughness = 0.6
	var accent_mat := StandardMaterial3D.new()
	accent_mat.albedo_color = ThemeManager.TEAL
	accent_mat.emission_enabled = true
	accent_mat.emission = ThemeManager.TEAL
	accent_mat.emission_energy_multiplier = 1.4

	for side in [-1.0, 1.0]:
		var post := MeshInstance3D.new()
		var post_mesh := BoxMesh.new()
		post_mesh.size = Vector3(0.36, 5.0, 0.36)
		post.mesh = post_mesh
		post.position = Vector3(side * (ROAD_HALF_WIDTH + 1.6), 2.5, 0.0)
		post.material_override = post_mat
		gate.add_child(post)

	var bar := MeshInstance3D.new()
	var bar_mesh := BoxMesh.new()
	bar_mesh.size = Vector3((ROAD_HALF_WIDTH + 1.6) * 2.0, 0.34, 0.34)
	bar.mesh = bar_mesh
	bar.position = Vector3(0.0, 5.0, 0.0)
	bar.material_override = accent_mat
	gate.add_child(bar)

	var banner := Label3D.new()
	banner.text = text
	banner.font = ThemeManager.font_display
	banner.font_size = 96
	banner.pixel_size = 0.012
	banner.outline_size = 0
	banner.shaded = false
	banner.double_sided = true
	banner.modulate = Color("0f172a")
	banner.position = Vector3(0.0, 4.58, 0.0)
	gate.add_child(banner)
	return gate


func _apply_environment() -> void:
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = _biome["sky_top"]
	sky_material.sky_horizon_color = _biome["sky_horizon"]
	sky_material.sky_curve = 0.18
	sky_material.ground_bottom_color = _biome["ground"].darkened(0.55)
	sky_material.ground_horizon_color = _biome["sky_horizon"].darkened(0.2)
	sky_material.sun_angle_max = 7.0
	sky_material.sun_curve = 0.08

	var sky := Sky.new()
	sky.sky_material = sky_material
	sky.radiance_size = Sky.RADIANCE_SIZE_256

	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.ambient_light_energy = 0.92
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	environment.tonemap_mode = Environment.TONE_MAPPER_ACES
	environment.tonemap_white = 4.0
	environment.glow_enabled = true
	environment.glow_intensity = 0.3
	environment.glow_bloom = 0.06
	environment.glow_hdr_threshold = 0.95
	environment.fog_enabled = true
	environment.fog_light_color = _biome["fog"]
	environment.fog_light_energy = 0.7
	environment.fog_density = _biome["fog_density"]
	environment.fog_sun_scatter = 0.28
	environment.fog_aerial_perspective = 0.35
	environment.fog_sky_affect = 0.25
	environment.volumetric_fog_enabled = true
	environment.volumetric_fog_density = 0.005
	environment.volumetric_fog_length = 120.0
	environment.volumetric_fog_albedo = _biome["fog"]
	environment.volumetric_fog_anisotropy = 0.45
	environment.ssao_enabled = true
	environment.ssao_radius = 1.6
	environment.ssao_intensity = 1.6
	environment.adjustment_enabled = true
	environment.adjustment_contrast = 1.06
	environment.adjustment_saturation = 1.08
	environment.adjustment_brightness = 1.05
	world_env.environment = environment

	sun.light_color = _biome["sun"]
	sun.light_energy = _biome["sun_energy"]
	sun.rotation_degrees = Vector3(-38.0, 41.0, 0.0)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 240.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_blend_splits = true
	sun.shadow_blur = 1.5
	sun.light_angular_distance = 1.1


# -------------------------------------------------------------- pacenotes -----

func _build_pacenotes() -> void:
	var last_index := -999
	for i in range(2, _points.size() - 2):
		var prev := (_points[i] - _points[i - 2]).normalized()
		var next := (_points[i + 2] - _points[i]).normalized()
		var angle := prev.signed_angle_to(next, Vector3.UP)
		var per_metre := absf(angle) / (SAMPLE_STEP * 2.0)
		if per_metre < 0.0055:
			continue
		var severity := _severity_for(1.0 / per_metre)
		if severity < 2:
			continue
		if i - last_index < 18:
			continue
		last_index = i
		_notes.append({
			"index": i,
			"severity": severity,
			"direction": -1 if angle > 0.0 else 1,
			"hazards": ["DON'T CUT"] if severity >= 5 else [],
		})


func _severity_for(radius: float) -> int:
	if radius < 18.0:
		return 6
	if radius < 30.0:
		return 5
	if radius < 46.0:
		return 4
	if radius < 70.0:
		return 3
	if radius < 110.0:
		return 2
	return 1


# ------------------------------------------------------------------ racing ----

func _place_car() -> void:
	var point := _points[_sample_index]
	var forward := (_points[_sample_index + 4] - point).normalized()
	# place_at already lifts the car clear of the road; adding more here made
	# every stage start with a one-metre drop.
	car.place_at(point, forward)
	car.drive_enabled = false
	car.hold = true
	chase_camera.global_position = car.global_position - forward * 8.6 + Vector3.UP * 3.5


func _process(delta: float) -> void:
	if _finished:
		_update_flashes(delta)
		_update_camera(delta)
		return

	_clock += delta
	_update_flashes(delta)

	if not _running:
		_countdown -= delta
		if _countdown <= 0.0:
			_running = true
			car.drive_enabled = true
			car.hold = false
		hud.update_timer(0.0, 0.0)
		hud.update_speed_and_gear(0.0, 0, 900.0)
		hud.set_damage(car.damage_pct())
		_update_camera(delta)
		return

	_time += delta
	_update_progress()
	_top_speed = maxf(_top_speed, car.speed_kmh)
	hud.update_timer(_time, _progress)
	hud.update_speed_and_gear(car.speed_kmh, car.hud_gear(), car.rpm)
	hud.set_damage(car.damage_pct())
	_check_sectors()
	_check_pacenotes()
	_check_finish()
	_check_bounds()
	_update_camera(delta)


func _update_progress() -> void:
	var pos := car.global_position
	var best := _sample_index
	var best_distance := INF
	var last := mini(_points.size() - 1, _sample_index + 26)
	for i in range(maxi(_sample_index - 4, 0), last + 1):
		var p := _points[i]
		var d := (p.x - pos.x) * (p.x - pos.x) + (p.z - pos.z) * (p.z - pos.z)
		if d < best_distance:
			best_distance = d
			best = i
	_sample_index = best
	_progress = float(best) / float(_points.size() - 1)


func _check_sectors() -> void:
	if _sector >= 2:
		return
	var threshold := 0.3333 if _sector == 0 else 0.6666
	if _progress < threshold:
		return
	_sector_times.append(_time)
	_respawn_index = maxi(_respawn_index, _sample_index - 6)
	var gold_splits: Array = _stage["gold_splits"]
	var target: float = gold_splits[_sector]
	hud.show_sector_delta(_time - target)
	_sector += 1


func _check_pacenotes() -> void:
	# A corner that slipped inside the call window must be retired, not left at
	# the head of the queue: one missed note used to silence the whole stage.
	while _note_cursor < _notes.size():
		var note: Dictionary = _notes[_note_cursor]
		var samples_ahead: int = int(note["index"]) - _sample_index
		var distance := float(samples_ahead) * SAMPLE_STEP
		if distance < 8.0:
			_note_cursor += 1
			continue
		if distance > _note_lead_metres():
			return
		_note_cursor += 1
		var text := ("LEFT %d" if int(note["direction"]) < 0 else "RIGHT %d") % int(note["severity"])
		hud.show_pacenote(int(note["severity"]), int(note["direction"]), text,
			note["hazards"], int(distance))
		return


## The co-driver calls a corner a fixed number of *seconds* ahead, so the note
## arrives at the same point in the braking zone at any speed.
func _note_lead_metres() -> float:
	var seconds := 2.0
	match str(Rally.assists.get("notes", "NORMAL")):
		"EARLY":
			seconds = 3.0
		"LATE":
			seconds = 1.2
	var speed_mps := maxf(car.speed_kmh / 3.6, 14.0)
	return clampf(speed_mps * seconds, 35.0, 165.0)


func _check_finish() -> void:
	if _progress < 0.996:
		return
	_finished = true
	car.drive_enabled = false
	car.hold = true
	while _sector_times.size() < 2:
		_sector_times.append(0.0)
	var third := _time / 3.0
	var splits: Array = [
		_sector_times[0],
		_sector_times[1] - _sector_times[0],
		maxf(_time - _sector_times[1], 0.001),
	] if _sector_times.size() >= 2 and _sector_times[1] > 0.0 else [third, third, third]
	# Wear carries into the next stage until the service park repairs it.
	Rally.set_stage_damage(car.damage_pct())
	var result := Rally.make_result(_time, splits, _top_speed, Rally.selected_stage)
	Rally.record_result(result)
	hud.show_stage_result(result)


func _check_bounds() -> void:
	var limit := TERRAIN_SIZE * 0.5 - 6.0
	var pos := car.global_position
	if absf(pos.x) > limit or absf(pos.z) > limit:
		_respawn()


func _respawn() -> void:
	var index := clampi(_respawn_index, START_SAMPLE, _points.size() - 8)
	var point := _points[index]
	var forward := (_points[index + 3] - point).normalized()
	car.hold = false
	car.place_at(point + Vector3.UP * 0.5, forward)
	_sample_index = index
	_camera_shake = 0.6
	hud.alert("RESPAWN AT SPLIT")


func _on_landed(impact: float) -> void:
	_camera_shake = clampf(_camera_shake + impact / 16.0, 0.0, 1.2)


func _update_flashes(delta: float) -> void:
	if _flashes.is_empty():
		return
	_flash_timer -= delta
	if _flash_timer <= 0.0:
		_flash_timer = randf_range(0.35, 1.6)
		var index := randi() % _flashes.size()
		_flashes[index].visible = true
		_flash_until[index] = _clock + 0.06
	for i in _flashes.size():
		if _flashes[i].visible and _clock > _flash_until[i]:
			_flashes[i].visible = false


func _update_camera(delta: float) -> void:
	var basis := car.global_transform.basis
	var forward := -Vector3(basis.z.x, 0.0, basis.z.z)
	if forward.length_squared() < 0.01:
		forward = Vector3.FORWARD
	forward = forward.normalized()

	var speed_ratio := clampf(car.speed_kmh / 190.0, 0.0, 1.0)
	var distance := 8.4 + speed_ratio * 1.6
	var height := 3.3 + speed_ratio * 0.35
	var desired := car.global_position - forward * distance + Vector3.UP * height
	desired.y = maxf(desired.y, height_at(desired.x, desired.z) + 1.5)

	# Never let a hill or a trunk sit between the camera and the car.
	var focus := car.global_position + Vector3.UP * 1.2
	var query := PhysicsRayQueryParameters3D.create(focus, desired, 1, [car.get_rid()])
	var obstruction := get_world_3d().direct_space_state.intersect_ray(query)
	if not obstruction.is_empty():
		var hit_pos: Vector3 = obstruction["position"]
		var pull := maxf(focus.distance_to(hit_pos) - 0.5, 2.2)
		desired = focus + (desired - focus).normalized() * pull

	# Landing thud and gravel buzz, decaying quickly.
	_camera_shake = maxf(_camera_shake - delta * 2.4, 0.0)
	var rumble := speed_ratio * 0.035 + _camera_shake * 0.32
	desired += Vector3(sin(_clock * 37.0), sin(_clock * 53.0 + 1.7), 0.0) * rumble

	var weight := 1.0 - exp(-delta * 5.0)
	chase_camera.global_position = chase_camera.global_position.lerp(desired, weight)
	var target := car.global_position + Vector3.UP * 1.15 + forward * (4.5 + speed_ratio * 2.0)
	chase_camera.look_at(target, Vector3.UP)
	var target_fov := 60.0 + 13.0 * speed_ratio
	chase_camera.fov = lerpf(chase_camera.fov, target_fov, 1.0 - exp(-delta * 2.2))


func _restart() -> void:
	get_tree().paused = false
	get_tree().reload_current_scene()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		# physical_keycode so R works on non-QWERTY layouts too.
		var key := (event as InputEventKey).physical_keycode
		if key == 0:
			key = (event as InputEventKey).keycode
		if key == KEY_R and not _finished:
			get_viewport().set_input_as_handled()
			_respawn()
