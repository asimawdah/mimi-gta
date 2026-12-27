class_name Player
extends CharacterBody3D
## On-foot courier: camera-relative walk, sprint, and a simple block figure.

const WALK_SPEED := 5.4
const SPRINT_SPEED := 8.6
const ACCEL := 28.0
const FRICTION := 22.0
const JUMP_VELOCITY := 5.2
const MAX_HEALTH := 100.0

var game: Node
var health: float = MAX_HEALTH
var driving: bool = false
var _model: Node3D
var _leg_l: Node3D
var _leg_r: Node3D
var _arm_l: Node3D
var _arm_r: Node3D
var _step: float = 0.0
var _hurt_cooldown: float = 0.0


func _ready() -> void:
	collision_layer = 2
	collision_mask = 1 | 4 | 8
	floor_snap_length = 0.25
	_build_visuals()
	var col := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.32
	capsule.height = 1.7
	col.shape = capsule
	col.position = Vector3(0.0, 0.85, 0.0)
	add_child(col)


func planar_speed() -> float:
	return Vector2(velocity.x, velocity.z).length()


func apply_hit(amount: float) -> void:
	if driving or _hurt_cooldown > 0.0:
		return
	_hurt_cooldown = 0.45
	health = maxf(0.0, health - amount)


func set_driving(on: bool) -> void:
	driving = on
	visible = not on
	collision_layer = 0 if on else 2
	collision_mask = 0 if on else (1 | 4 | 8)
	velocity = Vector3.ZERO


func respawn_at(pos: Vector3) -> void:
	health = MAX_HEALTH
	global_position = pos
	velocity = Vector3.ZERO
	set_driving(false)


func _physics_process(delta: float) -> void:
	_hurt_cooldown = maxf(0.0, _hurt_cooldown - delta)
	if driving:
		return
	if not is_on_floor():
		velocity += get_gravity() * delta
	elif Input.is_action_just_pressed("handbrake"):
		velocity.y = JUMP_VELOCITY

	var input := Input.get_vector("steer_left", "steer_right", "accelerate", "brake")
	var cam := get_viewport().get_camera_3d()
	var wish := Vector3.ZERO
	if cam != null:
		var yaw := Basis(Vector3.UP, cam.global_rotation.y)
		wish = yaw * Vector3(input.x, 0.0, input.y)
		wish.y = 0.0
		if wish.length() > 1.0:
			wish = wish.normalized()
	var speed := SPRINT_SPEED if Input.is_action_pressed("sprint") else WALK_SPEED
	var planar := Vector2(velocity.x, velocity.z)
	if wish.length() > 0.05:
		planar = planar.move_toward(Vector2(wish.x, wish.z) * speed, ACCEL * delta)
		_model.rotation.y = lerp_angle(_model.rotation.y, atan2(-wish.x, -wish.z), clampf(delta * 12.0, 0.0, 1.0))
	else:
		planar = planar.move_toward(Vector2.ZERO, FRICTION * delta)
	velocity.x = planar.x
	velocity.z = planar.y
	move_and_slide()
	_animate(delta)
	_check_vehicle_hits()


func _check_vehicle_hits() -> void:
	for i: int in get_slide_collision_count():
		var other := get_slide_collision(i).get_collider()
		if other is Vehicle:
			var car := other as Vehicle
			var impact := absf(car.current_speed)
			if impact > 4.0:
				apply_hit(8.0 + impact * 1.6)
				if game != null:
					game.report_crime(1, "Hit and run")


func _animate(delta: float) -> void:
	var moving := planar_speed()
	_step += delta * (8.0 if moving > 6.0 else 5.5) * clampf(moving / 3.0, 0.0, 1.0)
	var swing := sin(_step) * clampf(moving / 5.0, 0.0, 1.0) * 0.55
	_leg_l.rotation.x = swing
	_leg_r.rotation.x = -swing
	_arm_l.rotation.x = -swing * 0.7
	_arm_r.rotation.x = swing * 0.7


func _build_visuals() -> void:
	_model = Node3D.new()
	_model.name = "Model"
	add_child(_model)
	var skin := _mat(Color("e0b089"))
	var shirt := _mat(Color("2f6fed"))
	var pants := _mat(Color("243044"))
	var shoes := _mat(Color("1a1d24"))
	_box(_model, "Torso", Vector3(0.46, 0.58, 0.28), Vector3(0.0, 1.12, 0.0), shirt)
	_box(_model, "Head", Vector3(0.28, 0.28, 0.28), Vector3(0.0, 1.56, 0.0), skin)
	_leg_l = _limb("LegL", Vector3(-0.12, 0.78, 0.0), pants, shoes)
	_leg_r = _limb("LegR", Vector3(0.12, 0.78, 0.0), pants, shoes)
	_arm_l = _arm("ArmL", Vector3(-0.32, 1.32, 0.0), shirt, skin)
	_arm_r = _arm("ArmR", Vector3(0.32, 1.32, 0.0), shirt, skin)


func _limb(node_name: String, pos: Vector3, pants: Material, shoes: Material) -> Node3D:
	var pivot := Node3D.new()
	pivot.name = node_name
	pivot.position = pos
	_model.add_child(pivot)
	_box(pivot, "Pants", Vector3(0.16, 0.62, 0.18), Vector3(0.0, -0.31, 0.0), pants)
	_box(pivot, "Shoe", Vector3(0.18, 0.1, 0.26), Vector3(0.0, -0.64, -0.03), shoes)
	return pivot


func _arm(node_name: String, pos: Vector3, shirt: Material, skin: Material) -> Node3D:
	var pivot := Node3D.new()
	pivot.name = node_name
	pivot.position = pos
	_model.add_child(pivot)
	_box(pivot, "Sleeve", Vector3(0.14, 0.5, 0.14), Vector3(0.0, -0.22, 0.0), shirt)
	_box(pivot, "Hand", Vector3(0.12, 0.12, 0.12), Vector3(0.0, -0.5, 0.0), skin)
	return pivot


func _box(parent: Node3D, node_name: String, size: Vector3, pos: Vector3, material: Material) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.material_override = material
	mi.position = pos
	parent.add_child(mi)


func _mat(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.7
	return m
