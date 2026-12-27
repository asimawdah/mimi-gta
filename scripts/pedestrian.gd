class_name Pedestrian
extends CharacterBody3D
## Sidewalk walker that panics near fast cars and stays down after a hit.

const WALK_SPEED := 1.55
const FLEE_SPEED := 4.4

var game: Node
var knocked: bool = false
var _target: Vector3 = Vector3.ZERO
var _down_timer: float = 0.0
var _model: Node3D
var _rng := RandomNumberGenerator.new()
var _shirt: Color = Color("c45c4a")


func setup(spots: Array[Vector3], shirt: Color) -> void:
	_shirt = shirt
	_rng.randomize()
	if spots.is_empty():
		_target = global_position
	else:
		global_position = spots[_rng.randi() % spots.size()]
		_pick_target(spots)
	_build_visuals()


func knock_down(from: Vector3) -> void:
	if knocked:
		return
	knocked = true
	_down_timer = 4.5
	var away := global_position - from
	away.y = 0.0
	if away.length() < 0.05:
		away = Vector3.RIGHT
	velocity = away.normalized() * 6.0 + Vector3.UP * 2.4
	if game != null:
		game.report_crime(1, "Pedestrian hit")


func _ready() -> void:
	collision_layer = 8
	collision_mask = 1 | 2 | 4
	floor_snap_length = 0.2
	add_to_group("pedestrians")
	var col := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.28
	capsule.height = 1.6
	col.shape = capsule
	col.position = Vector3(0.0, 0.8, 0.0)
	add_child(col)


func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity += get_gravity() * delta
	if knocked:
		_down_timer -= delta
		velocity.x = move_toward(velocity.x, 0.0, 8.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 8.0 * delta)
		_model.rotation.x = lerpf(_model.rotation.x, -PI * 0.5, clampf(delta * 8.0, 0.0, 1.0))
		move_and_slide()
		if _down_timer <= 0.0:
			knocked = false
			_model.rotation.x = 0.0
		return

	_model.rotation.x = 0.0
	var threat := _nearby_threat()
	var goal := _target
	var speed := WALK_SPEED
	if threat != Vector3.ZERO:
		var away := global_position - threat
		away.y = 0.0
		goal = global_position + away.normalized() * 6.0
		speed = FLEE_SPEED
	var to_goal := goal - global_position
	to_goal.y = 0.0
	if to_goal.length() < 0.7:
		if game != null:
			_pick_target(CityWorld.sidewalk_spots())
		velocity.x = 0.0
		velocity.z = 0.0
	else:
		var dir := to_goal.normalized()
		velocity.x = dir.x * speed
		velocity.z = dir.z * speed
		_model.rotation.y = lerp_angle(_model.rotation.y, atan2(-dir.x, -dir.z), clampf(delta * 8.0, 0.0, 1.0))
	move_and_slide()


func _pick_target(spots: Array[Vector3]) -> void:
	if spots.is_empty():
		return
	_target = spots[_rng.randi() % spots.size()]


func _nearby_threat() -> Vector3:
	if game == null:
		return Vector3.ZERO
	for node: Node in get_tree().get_nodes_in_group("vehicles"):
		var car := node as Vehicle
		if car == null:
			continue
		if absf(car.current_speed) < 6.0:
			continue
		if car.global_position.distance_to(global_position) < 7.5:
			return car.global_position
	return Vector3.ZERO


func _build_visuals() -> void:
	_model = Node3D.new()
	_model.name = "Model"
	add_child(_model)
	var skin := _mat(Color("d7a57a") if _rng.randf() > 0.45 else Color("8d5a3c"))
	var shirt := _mat(_shirt)
	var pants := _mat(Color("2b3340") if _rng.randf() > 0.5 else Color("3d4a3a"))
	_box("Torso", Vector3(0.42, 0.54, 0.26), Vector3(0.0, 1.08, 0.0), shirt)
	_box("Head", Vector3(0.26, 0.26, 0.26), Vector3(0.0, 1.5, 0.0), skin)
	_box("LegL", Vector3(0.15, 0.7, 0.16), Vector3(-0.11, 0.4, 0.0), pants)
	_box("LegR", Vector3(0.15, 0.7, 0.16), Vector3(0.11, 0.4, 0.0), pants)


func _box(node_name: String, size: Vector3, pos: Vector3, material: Material) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.material_override = material
	mi.position = pos
	_model.add_child(mi)


func _mat(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.75
	return m
