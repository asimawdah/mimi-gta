class_name CityWorld
extends RefCounted
## Builds "Liberty Blocks": a compact 5x5 street grid with procedural buildings,
## a park, sidewalks, road markings, streetlights and collision.

const GRID := [-56.0, -28.0, 0.0, 28.0, 56.0]
const BLOCK_CENTERS := [-42.0, -14.0, 14.0, 42.0]
const ROAD_WIDTH := 9.4
const ROAD_HALF := 4.7
const CITY_EDGE := 67.0
const FLOOR_Y := 0.06
const PARK_BLOCK := Vector2i(2, 1) # x = 14, z = -14

const BUILDING_SHADER := preload("res://shaders/building.gdshader")

const WALL_PALETTE := [
	Color("c9b79c"), Color("b5654f"), Color("a34a3f"), Color("5f7f8c"),
	Color("d6c6a8"), Color("8c6a56"), Color("c98f5a"), Color("6f7d6a"),
	Color("d8a48f"), Color("9aa3ad"), Color("ba8f5e"), Color("7a5f7d"),
	Color("e2d3bd"), Color("4e667a"), Color("b8896a"),
]
const ACCENT_PALETTE := [Color("e3a53b"), Color("2f8f83"), Color("b7423a"), Color("3b6ea5"), Color("d9d2c3"), Color("7e4c8f")]
const ROOF_COLOR := Color("262a30")

var city_root: Node3D
var buildings_built: int = 0
var _rng := RandomNumberGenerator.new()
var _materials: Dictionary = {}
var _root_parent: Node3D


func build(parent: Node3D) -> void:
	_root_parent = parent
	city_root = Node3D.new()
	city_root.name = "City"
	parent.add_child(city_root)
	_rng.seed = 20261227

	_build_ground()
	_build_roads()
	_build_blocks()
	_build_park()
	_build_props()
	_build_boundary()


static func grid_pos(node: Vector2i) -> Vector3:
	return Vector3(GRID[node.x], 0.0, GRID[node.y])


static func nearest_node(pos: Vector3) -> Vector2i:
	var ix: int = clampi(roundi((pos.x + 56.0) / 28.0), 0, 4)
	var iz: int = clampi(roundi((pos.z + 56.0) / 28.0), 0, 4)
	return Vector2i(ix, iz)


static func sidewalk_spots() -> Array[Vector3]:
	var spots: Array[Vector3] = []
	for gx: float in GRID:
		for gz: float in GRID:
			for sx: float in [-1.0, 1.0]:
				for sz: float in [-1.0, 1.0]:
					var p := Vector3(gx + sx * 5.9, FLOOR_Y + 0.02, gz + sz * 5.9)
					if absf(p.x) < 63.0 and absf(p.z) < 63.0:
						spots.append(p)
	return spots


static func block_center(ix: int, iz: int) -> Vector3:
	return Vector3(BLOCK_CENTERS[ix], FLOOR_Y, BLOCK_CENTERS[iz])


func _mat(color: Color, roughness: float = 0.82, metallic: float = 0.0, emission_energy: float = 0.0) -> StandardMaterial3D:
	var key := "%s|%.2f|%.2f|%.2f" % [color.to_html(true), roughness, metallic, emission_energy]
	if _materials.has(key):
		return _materials[key] as StandardMaterial3D
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	m.metallic = metallic
	if emission_energy > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = emission_energy
	_materials[key] = m
	return m


func _box(parent: Node3D, node_name: String, size: Vector3, pos: Vector3, material: Material, shadows: bool = true) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.material_override = material
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _cylinder(parent: Node3D, node_name: String, radius: float, height: float, pos: Vector3, material: Material, top_radius: float = -1.0, sides: int = 12) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.bottom_radius = radius
	mesh.top_radius = radius if top_radius < 0.0 else top_radius
	mesh.height = height
	mesh.radial_segments = sides
	mesh.rings = 1
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.material_override = material
	mi.position = pos
	parent.add_child(mi)
	return mi


func _sphere(parent: Node3D, node_name: String, radius: float, pos: Vector3, material: Material, squash: float = 1.0) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0 * squash
	mesh.radial_segments = 10
	mesh.rings = 5
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.material_override = material
	mi.position = pos
	parent.add_child(mi)
	return mi


func _static_box(parent: Node3D, node_name: String, size: Vector3, pos: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = node_name
	body.collision_layer = 1
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	body.position = pos
	parent.add_child(body)
	return body


func _multimesh(parent: Node3D, node_name: String, mesh: Mesh, material: Material, transforms: Array[Transform3D]) -> void:
	if transforms.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = transforms.size()
	for i: int in transforms.size():
		mm.set_instance_transform(i, transforms[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	mmi.material_override = material
	parent.add_child(mmi)


func _build_ground() -> void:
	# Walkable collision slab whose top sits at y = 0.
	_static_box(city_root, "GroundCollider", Vector3(170.0, 1.0, 170.0), Vector3(0.0, -0.5, 0.0))
	# Grass shelf under the city.
	_box(city_root, "GrassShelf", Vector3(166.0, 0.2, 166.0), Vector3(0.0, -0.12, 0.0), _mat(Color("4d6b45"), 0.95))
	# Surrounding ocean plane (purely scenic, beyond the promenade wall).
	_box(city_root, "Ocean", Vector3(900.0, 0.1, 900.0), Vector3(0.0, -0.26, 0.0), _mat(Color("2c6f8e"), 0.25, 0.15))
	# Warm promenade paving around the outer rim.
	_box(city_root, "Promenade", Vector3(140.0, 0.08, 140.0), Vector3(0.0, -0.045, 0.0), _mat(Color("978f84"), 0.95))


func _build_roads() -> void:
	var roads := Node3D.new()
	roads.name = "Roads"
	city_root.add_child(roads)
	var asphalt := _mat(Color("2c3038"), 0.9)
	var asphalt_b := _mat(Color("30343d"), 0.9)
	var line := _mat(Color("e9d9a8"), 0.75, 0.0, 0.15)
	var white := _mat(Color("d9dde3"), 0.8)

	for gz: float in GRID:
		_box(roads, "RoadEW", Vector3(134.0, 0.08, ROAD_WIDTH), Vector3(0.0, -0.012, gz), asphalt_b, false)
	for gx: float in GRID:
		_box(roads, "RoadNS", Vector3(ROAD_WIDTH, 0.08, 134.0), Vector3(gx, -0.008, 0.0), asphalt, false)

	# Center lane dashes (skipped inside intersections).
	var dash_mesh := BoxMesh.new()
	dash_mesh.size = Vector3(0.16, 0.025, 1.7)
	var dash_xforms: Array[Transform3D] = []
	for gx: float in GRID:
		var z := -62.0
		while z <= 62.0:
			if _away_from_intersection(Vector3(gx, 0.0, z), 6.4):
				dash_xforms.append(Transform3D(Basis.IDENTITY, Vector3(gx, 0.04, z)))
			z += 4.2
	for gz: float in GRID:
		var x := -62.0
		while x <= 62.0:
			if _away_from_intersection(Vector3(x, 0.0, gz), 6.4):
				dash_xforms.append(Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(x, 0.042, gz)))
			x += 4.2
	_multimesh(roads, "LaneDashes", dash_mesh, line, dash_xforms)

	# Crosswalks around every intersection: five short bars on each approach.
	var cross_mesh := BoxMesh.new()
	cross_mesh.size = Vector3(0.52, 0.025, 2.2)
	var cross_xforms: Array[Transform3D] = []
	for gx: float in GRID:
		for gz: float in GRID:
			for s: float in [-1.0, 1.0]:
				# Across the N-S road, north and south of the intersection.
				for k: int in range(-3, 4):
					if k == 0:
						continue
					cross_xforms.append(Transform3D(Basis.IDENTITY, Vector3(gx + float(k) * 0.95, 0.045, gz + s * 5.65)))
				# Across the E-W road, west and east of the intersection.
				for k: int in range(-3, 4):
					if k == 0:
						continue
					cross_xforms.append(Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(gx + s * 5.65, 0.047, gz + float(k) * 0.95)))
	_multimesh(roads, "Crosswalks", cross_mesh, white, cross_xforms)


func _away_from_intersection(pos: Vector3, radius: float) -> bool:
	for gx: float in GRID:
		for gz: float in GRID:
			if absf(pos.x - gx) < radius and absf(pos.z - gz) < radius:
				return false
	return true


func _build_blocks() -> void:
	var blocks := Node3D.new()
	blocks.name = "Blocks"
	city_root.add_child(blocks)
	var sidewalk := _mat(Color("b8b2a8"), 0.9)
	var curb := _mat(Color("8d8982"), 0.88)
	var curb_trim := _mat(Color("d1cbc1"), 0.85)

	for ix: int in range(4):
		for iz: int in range(4):
			var center: Vector3 = block_center(ix, iz)
			# Curb ring + raised sidewalk pad (visual only; physics slab is flat).
			_box(blocks, "Curb", Vector3(19.6, 0.09, 19.6), Vector3(center.x, 0.0, center.z), curb, false)
			_box(blocks, "Sidewalk", Vector3(19.0, 0.10, 19.0), Vector3(center.x, 0.02, center.z), sidewalk, false)
			_box(blocks, "CurbTrim", Vector3(17.3, 0.03, 17.3), Vector3(center.x, 0.065, center.z), curb_trim, false)
			if Vector2i(ix, iz) == PARK_BLOCK:
				continue
			_build_block_buildings(blocks, center, ix, iz)


func _build_block_buildings(parent: Node3D, center: Vector3, ix: int, iz: int) -> void:
	var span := 15.2
	var roll := _rng.randf()
	var outer := ix == 0 or ix == 3 or iz == 0 or iz == 3

	if outer and roll < 0.42:
		# Skyline tower.
		var w := _rng.randf_range(10.0, 12.4)
		var d := _rng.randf_range(10.0, 12.4)
		var h := _rng.randf_range(30.0, 48.0)
		_building(parent, Vector3(center.x, 0.0, center.z), w, d, h)
	elif roll < 0.58:
		# Duplex split along X.
		var gap := 0.8
		var w1 := _rng.randf_range(6.3, span - gap - 6.3)
		var w2 := span - gap - w1
		var h1 := _rng.randf_range(13.0, 27.0)
		var h2 := _rng.randf_range(11.0, 24.0)
		_building(parent, Vector3(center.x - span * 0.5 + w1 * 0.5, 0.0, center.z), w1, span, h1)
		_building(parent, Vector3(center.x + span * 0.5 - w2 * 0.5, 0.0, center.z), w2, span, h2)
	elif roll < 0.8:
		# Duplex split along Z.
		var gap := 0.8
		var d1 := _rng.randf_range(6.3, span - gap - 6.3)
		var d2 := span - gap - d1
		var h1 := _rng.randf_range(12.0, 26.0)
		var h2 := _rng.randf_range(12.0, 28.0)
		_building(parent, Vector3(center.x, 0.0, center.z - span * 0.5 + d1 * 0.5), span, d1, h1)
		_building(parent, Vector3(center.x, 0.0, center.z + span * 0.5 - d2 * 0.5), span, d2, h2)
	else:
		# Four compact corner buildings around an alley.
		var gap := 0.9
		var cell := (span - gap) * 0.5
		for sx: float in [-1.0, 1.0]:
			for sz: float in [-1.0, 1.0]:
				var bx := center.x + sx * (cell * 0.5 + gap * 0.5)
				var bz := center.z + sz * (cell * 0.5 + gap * 0.5)
				var h := _rng.randf_range(10.0, 22.0)
				if outer and _rng.randf() < 0.35:
					h += _rng.randf_range(6.0, 14.0)
				_building(parent, Vector3(bx, 0.0, bz), cell, cell, h)


func _building(parent: Node3D, base: Vector3, width: float, depth: float, height: float) -> void:
	buildings_built += 1
	var idx := buildings_built
	var wall_color: Color = WALL_PALETTE[_rng.randi() % WALL_PALETTE.size()]
	# Slight value variation so neighboring buildings of one hue still differ.
	wall_color = wall_color.lightened(_rng.randf_range(-0.08, 0.08))
	var accent: Color = ACCENT_PALETTE[_rng.randi() % ACCENT_PALETTE.size()]
	var mat := ShaderMaterial.new()
	mat.shader = BUILDING_SHADER
	mat.set_shader_parameter(&"wall_color", wall_color)
	mat.set_shader_parameter(&"roof_color", ROOF_COLOR)
	mat.set_shader_parameter(&"facade_size", Vector2(maxf(width, depth), height))
	mat.set_shader_parameter(&"lit_ratio", _rng.randf_range(0.24, 0.44))

	var center := Vector3(base.x, FLOOR_Y + height * 0.5, base.z)
	_box(parent, "Building_%02d" % idx, Vector3(width, height, depth), center, mat)

	# Ledge / awning band above the ground-floor shopfronts.
	var band_y := FLOOR_Y + 3.15
	_box(parent, "Ledge_%02d" % idx, Vector3(width + 0.36, 0.22, depth + 0.36), Vector3(base.x, band_y, base.z), _mat(accent.darkened(0.08), 0.72))

	# Roof slab, AC units and occasional water tower.
	var top_y := FLOOR_Y + height
	_box(parent, "Roof_%02d" % idx, Vector3(width + 0.3, 0.3, depth + 0.3), Vector3(base.x, top_y + 0.15, base.z), _mat(Color("2a2d33"), 0.9))
	var roof_units := _rng.randi_range(1, 2 if width > 8.0 else 1)
	for u: int in roof_units:
		var ux := base.x + _rng.randf_range(-width * 0.28, width * 0.28)
		var uz := base.z + _rng.randf_range(-depth * 0.28, depth * 0.28)
		var uw := _rng.randf_range(1.1, 1.9)
		_box(parent, "RoofAC_%02d_%d" % [idx, u], Vector3(uw, 0.75, uw * 0.85), Vector3(ux, top_y + 0.3 + 0.38, uz), _mat(Color("7d838b"), 0.65, 0.35))
	if height < 24.0 and _rng.randf() < 0.3 and width > 6.0:
		var tx := base.x + _rng.randf_range(-width * 0.2, width * 0.2)
		var tz := base.z + _rng.randf_range(-depth * 0.2, depth * 0.2)
		_cylinder(parent, "WaterTower_%02d" % idx, 1.15, 1.9, Vector3(tx, top_y + 2.25, tz), _mat(Color("6b5140"), 0.85), -1.0, 10)
		_cylinder(parent, "WaterTowerCap_%02d" % idx, 1.3, 0.45, Vector3(tx, top_y + 3.35, tz), _mat(Color("4b3a30"), 0.85), 0.25, 10)

	# Collision.
	_static_box(parent, "Col_Building_%02d" % idx, Vector3(width, height, depth), center)


func _build_park() -> void:
	var center: Vector3 = block_center(PARK_BLOCK.x, PARK_BLOCK.y)
	var park := Node3D.new()
	park.name = "LibertyPark"
	city_root.add_child(park)
	var grass := _mat(Color("4f7d4a"), 0.95)
	var path := _mat(Color("c4b9a5"), 0.9)
	var water := _mat(Color("58b7cf"), 0.18, 0.25, 0.35)
	var stone := _mat(Color("a29c92"), 0.85)

	_box(park, "ParkGrass", Vector3(15.2, 0.08, 15.2), Vector3(center.x, 0.055, center.z), grass, false)
	# Crossing paths.
	_box(park, "PathNS", Vector3(1.9, 0.04, 15.2), Vector3(center.x, 0.1, center.z), path, false)
	_box(park, "PathEW", Vector3(15.2, 0.04, 1.9), Vector3(center.x, 0.102, center.z), path, false)
	# Central fountain.
	_cylinder(park, "FountainBasin", 2.25, 0.55, Vector3(center.x, 0.36, center.z), stone, 2.25, 16)
	_cylinder(park, "FountainWater", 1.95, 0.08, Vector3(center.x, 0.66, center.z), water, 1.95, 16)
	_cylinder(park, "FountainColumn", 0.32, 1.35, Vector3(center.x, 1.1, center.z), stone, 0.24, 10)
	_cylinder(park, "FountainBowl", 1.0, 0.26, Vector3(center.x, 1.82, center.z), stone, 1.25, 14)
	_cylinder(park, "FountainSpray", 0.14, 1.25, Vector3(center.x, 2.55, center.z), _mat(Color("bde9f5"), 0.2, 0.1, 0.5), 0.03, 8)
	_static_box(park, "Col_Fountain", Vector3(3.6, 1.2, 3.6), Vector3(center.x, 0.6, center.z))

	# Trees in the four lawn quadrants.
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_tree(park, Vector3(center.x + sx * 4.9, 0.1, center.z + sz * 4.9), _rng.randf_range(0.95, 1.25))
			_tree(park, Vector3(center.x + sx * 6.2, 0.1, center.z + sz * 2.3), _rng.randf_range(0.75, 1.0))
	# Benches facing the fountain.
	for sx: float in [-1.0, 1.0]:
		_box(park, "Bench", Vector3(1.9, 0.14, 0.55), Vector3(center.x + sx * 3.4, 0.52, center.z), _mat(Color("7c5536"), 0.8))
		_box(park, "BenchBack", Vector3(1.9, 0.6, 0.12), Vector3(center.x + sx * 3.4, 0.82, center.z + 0.3), _mat(Color("6a462c"), 0.8))
	# Flower beds as colored low disks.
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_cylinder(park, "FlowerBed", 1.1, 0.12, Vector3(center.x + sx * 5.4, 0.17, center.z + sz * 2.9), _mat(Color("b9526a") if sx * sz > 0.0 else Color("d9a441"), 0.9), -1.0, 12)


func _tree(parent: Node3D, pos: Vector3, scale: float) -> void:
	var tree := Node3D.new()
	tree.name = "Tree"
	tree.position = pos
	parent.add_child(tree)
	_cylinder(tree, "Trunk", 0.2 * scale, 2.4 * scale, Vector3(0.0, 1.2 * scale, 0.0), _mat(Color("5b4130"), 0.95), 0.14 * scale, 8)
	var greens := [Color("3f7142"), Color("4d8450"), Color("35633b"), Color("5b9150")]
	for i: int in 3:
		var g: Color = greens[(i + int(pos.x * 3.0 + pos.z * 7.0)) % greens.size() if (i + int(pos.x * 3.0 + pos.z * 7.0)) % greens.size() >= 0 else 0]
		var off := Vector3((float(i) - 1.0) * 0.55 * scale, (2.85 + (0.35 if i == 1 else 0.0)) * scale, (0.25 if i != 1 else -0.2) * scale)
		_sphere(tree, "Leaves", _rng.randf_range(1.0, 1.3) * scale, off, _mat(g, 0.95), 0.9)
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = 0.3 * scale
	cyl.height = 2.6 * scale
	shape.shape = cyl
	body.add_child(shape)
	body.position = Vector3(0.0, 1.3 * scale, 0.0)
	tree.add_child(body)


func _build_props() -> void:
	var props := Node3D.new()
	props.name = "Props"
	city_root.add_child(props)
	var pole_mat := _mat(Color("2d3238"), 0.55, 0.4)
	var lamp_mat := _mat(Color("ffe1a1"), 0.4, 0.0, 2.4)
	var light_count := 0
	for ix: int in range(6):
		# Streetlights sit at block mid-edges along every corridor: two per block.
		pass
	for bx: float in BLOCK_CENTERS:
		for bz: float in BLOCK_CENTERS:
			for sz: float in [-1.0, 1.0]:
				var p := Vector3(bx, 0.07, bz + sz * 8.95)
				if _is_park_side(p, bx, bz):
					continue
				_add_streetlight(props, p, Vector3(0.0, 0.0, sz), pole_mat, lamp_mat, light_count < 8)
				light_count += 1
	# Promenade trees for a greener skyline edge.
	var edge := 63.8
	for t: int in range(-2, 3):
		var along := float(t) * 24.0
		_tree(props, Vector3(edge, 0.07, along + 6.0), 0.95)
		_tree(props, Vector3(-edge, 0.07, along - 6.0), 0.95)
		_tree(props, Vector3(along - 6.0, 0.07, edge), 0.95)
		_tree(props, Vector3(along + 6.0, 0.07, -edge), 0.95)


func _is_park_side(pos: Vector3, bx: float, bz: float) -> bool:
	# Keep lights off the park's southern edge? Park uses all edges; none skipped.
	return false


func _add_streetlight(parent: Node3D, pos: Vector3, toward: Vector3, pole_mat: Material, lamp_mat: Material, with_light: bool) -> void:
	var lamp := Node3D.new()
	lamp.name = "Streetlight"
	lamp.position = pos
	parent.add_child(lamp)
	_cylinder(lamp, "Pole", 0.09, 4.8, Vector3(0.0, 2.4, 0.0), pole_mat, 0.06, 8)
	var dir := toward.z
	_box(lamp, "Arm", Vector3(0.09, 0.09, 1.25), Vector3(0.0, 4.75, dir * 0.6), pole_mat)
	_box(lamp, "Lamp", Vector3(0.34, 0.14, 0.46), Vector3(0.0, 4.68, dir * 1.22), lamp_mat, false)
	if with_light:
		var omni := OmniLight3D.new()
		omni.light_color = Color("ffd28a")
		omni.light_energy = 1.35
		omni.omni_range = 9.5
		omni.omni_attenuation = 1.4
		omni.shadow_enabled = false
		omni.position = Vector3(0.0, 4.35, dir * 1.22)
		lamp.add_child(omni)


func _build_boundary() -> void:
	var bounds := Node3D.new()
	bounds.name = "Boundary"
	city_root.add_child(bounds)
	var wall_mat := _mat(Color("8c8f95"), 0.9)
	var edge := CITY_EDGE
	# Low waterfront balustrade, visual + physics.
	for s: float in [-1.0, 1.0]:
		_box(bounds, "PromenadeWallX", Vector3(0.7, 1.15, 135.0), Vector3(s * edge, 0.5, 0.0), wall_mat)
		_box(bounds, "PromenadeWallZ", Vector3(135.0, 1.15, 0.7), Vector3(0.0, 0.5, s * edge), wall_mat)
		_static_box(bounds, "Col_WallX", Vector3(2.0, 6.0, 140.0), Vector3(s * (edge + 0.6), 3.0, 0.0))
		_static_box(bounds, "Col_WallZ", Vector3(140.0, 6.0, 2.0), Vector3(0.0, 3.0, s * (edge + 0.6)))
