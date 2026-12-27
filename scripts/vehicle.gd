class_name Vehicle
extends CharacterBody3D
## Arcade car: kinematic driving for the player, waypoint AI for traffic and police.

const LANE_OFFSET := 2.1
const BASE_Y := 0.035
const WHEEL_RADIUS := 0.36

var game: Node
var mode: String = "parked" # parked | traffic | police | player
var style: String = "sedan" # sedan | sport | van | taxi | police
var body_color: Color = Color("d6453d")
var vehicle_name: String = "Sedan"
var is_police: bool = false

# Driving
var top_speed: float = 29.0
var acceleration: float = 13.0
var reverse_top: float = 9.0
var brake_force: float = 26.0
var max_turn_rate: float = 2.15
var current_speed: float = 0.0

# AI navigation
var ai_max_speed: float = 9.0
var current_node: Vector2i = Vector2i.ZERO
var prev_node: Vector2i = Vector2i.ZERO
var route: Array[Vector2i] = []
var target_point: Vector3 = Vector3.ZERO
var chase_target: Node3D
var direct_chase: bool = false
var _police_goal_node: Vector2i = Vector2i(-1, -1)
var _ai_repath: float = 0.0
var _stuck_timer: float = 0.0
var _reverse_timer: float = 0.0
var _reverse_steer: float = 1.0
var _rng := RandomNumberGenerator.new()

# Visual state
var _steer_visual: float = 0.0
var _braking: bool = false
var _hit_cooldown: float = 0.0
var _siren_time: float = 0.0
var _wheel_spins: Array[Node3D] = []
var _front_pivots: Array[Node3D] = []
var _tail_mat: StandardMaterial3D
var _siren_red_mat: StandardMaterial3D
var _siren_blue_mat: StandardMaterial3D
var _siren_light: OmniLight3D
var _visual: Node3D


func _ready() -> void:
	collision_layer = 4
	collision_mask = 1 | 2 | 4 | 8
	floor_snap_length = 0.35
	floor_max_angle = deg_to_rad(46.0)
	_rng.seed = hash(name) ^ Time.get_ticks_usec() ^ randi()
	_build_visuals()


# ---------------------------------------------------------------------------
# Setup
# ---------------------------------------------------------------------------

func setup_parked(pos: Vector3, yaw: float) -> void:
	mode = "parked"
	global_position = Vector3(pos.x, BASE_Y, pos.z)
	rotation.y = yaw
	velocity = Vector3.ZERO
	current_speed = 0.0
	route.clear()


func setup_traffic(start_node: Vector2i, next_node: Vector2i, speed_limit: float = 9.0) -> void:
	mode = "traffic"
	ai_max_speed = speed_limit
	current_node = start_node
	prev_node = start_node
	route.clear()
	route.append(next_node)
	var dir := _dir_between(start_node, next_node)
	var right := Vector3(-dir.z, 0.0, dir.x)
	global_position = CityWorld.grid_pos(start_node) + right * LANE_OFFSET + dir * 8.0 + Vector3(0.0, BASE_Y, 0.0)
	rotation.y = _yaw_for(dir)
	velocity = Vector3.ZERO
	current_speed = 0.0
	direct_chase = false
	_set_ai_target(start_node, next_node)


func setup_police(start_node: Vector2i, target: Node3D) -> void:
	mode = "police"
	ai_max_speed = 15.5
	chase_target = target
	is_police = true
	current_node = start_node
	prev_node = start_node
	route.clear()
	direct_chase = false
	_police_goal_node = Vector2i(-1, -1)
	_plan_police_from(start_node)
	if not route.is_empty() and not direct_chase:
		var dir := _dir_between(current_node, route[0])
		var right := Vector3(-dir.z, 0.0, dir.x)
		global_position = CityWorld.grid_pos(current_node) + right * LANE_OFFSET + dir * 1.2 + Vector3(0.0, BASE_Y, 0.0)
		rotation.y = _yaw_for(dir)
	else:
		global_position = CityWorld.grid_pos(start_node) + Vector3(0.0, BASE_Y, 0.0)
	velocity = Vector3.ZERO
	current_speed = 0.0


func enter_player() -> void:
	mode = "player"
	is_police = false
	route.clear()
	direct_chase = false
	velocity = Vector3(0.0, velocity.y, 0.0)
	current_speed = velocity.dot(-global_transform.basis.z)
	_braking = false
	_stuck_timer = 0.0


func leave_player() -> void:
	mode = "parked"
	current_speed = 0.0
	velocity = Vector3.ZERO
	_braking = false
	_steer_visual = 0.0


func speed_kmh() -> float:
	return absf(current_speed) * 3.6


# ---------------------------------------------------------------------------
# Physics
# ---------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	_hit_cooldown = maxf(0.0, _hit_cooldown - delta)
	match mode:
		"player":
			_drive_player(delta)
		"traffic", "police":
			_drive_ai(delta)
		_:
			_park(delta)
	_update_visual_state(delta)


func _drive_player(delta: float) -> void:
	var fwd := -global_transform.basis.z
	var speed := velocity.dot(fwd)
	var throttle := Input.get_axis("brake", "accelerate")
	var steer_in := Input.get_axis("steer_left", "steer_right")
	var handbrake := Input.is_action_pressed("handbrake")
	_braking = false

	if throttle > 0.05:
		if speed < -0.6:
			speed = move_toward(speed, 0.0, brake_force * delta)
			_braking = true
		else:
			speed = move_toward(speed, top_speed, acceleration * delta)
	elif throttle < -0.05:
		if speed > 0.6:
			speed = move_toward(speed, 0.0, brake_force * delta)
			_braking = true
		else:
			speed = move_toward(speed, -reverse_top, acceleration * 0.8 * delta)
	else:
		speed = move_toward(speed, 0.0, 5.5 * delta)

	if handbrake:
		speed = move_toward(speed, 0.0, 15.0 * delta)
		_braking = true

	var speed_abs := absf(speed)
	var ratio := clampf(speed_abs / top_speed, 0.0, 1.0)
	var steer_scale := clampf(speed_abs / 4.2, 0.0, 1.0) * lerpf(1.0, 0.55, ratio)
	if speed < -0.2:
		steer_scale = -steer_scale
	rotation.y += -steer_in * max_turn_rate * steer_scale * delta
	_steer_visual = lerpf(_steer_visual, -steer_in, clampf(delta * 9.0, 0.0, 1.0))

	# Re-project velocity in the new heading: leaves a little lateral slip that grip removes.
	fwd = -global_transform.basis.z
	var right := global_transform.basis.x
	var lateral := velocity.dot(right)
	var grip := 2.0 if handbrake else 8.5
	lateral *= exp(-grip * delta)
	velocity = fwd * speed + right * lateral + Vector3(0.0, velocity.y, 0.0)
	current_speed = speed
	_apply_gravity(delta)
	var pre_velocity := velocity
	move_and_slide()
	_handle_impacts(pre_velocity)


func _drive_ai(delta: float) -> void:
	_update_ai_navigation(delta)
	var to_target := target_point - global_position
	to_target.y = 0.0
	var dist := to_target.length()
	if dist < 0.001:
		return
	var desired_yaw := atan2(-to_target.x, -to_target.z)
	var yaw_err := wrapf(desired_yaw - rotation.y, -PI, PI)

	var target_speed := ai_max_speed
	if absf(yaw_err) > 0.85:
		target_speed = 3.0
	elif absf(yaw_err) > 0.38:
		target_speed = ai_max_speed * 0.55
	if mode == "police" and direct_chase:
		target_speed = maxf(8.0, ai_max_speed * clampf(dist / 16.0, 0.45, 1.0))

	# Look ahead so traffic queues behind obstacles instead of piling into them.
	if _reverse_timer <= 0.0:
		var fwd_now := -global_transform.basis.z
		var origin := global_position + Vector3.UP * 0.95
		var look_len := 4.2 + absf(current_speed) * 0.55
		var mask := 1 if mode == "police" else (1 | 2 | 4 | 8)
		var query := PhysicsRayQueryParameters3D.create(origin, origin + fwd_now * look_len, mask, [get_rid()])
		var hit := get_world_3d().direct_space_state.intersect_ray(query)
		if not hit.is_empty():
			var hit_pos: Vector3 = hit["position"]
			var gap := origin.distance_to(hit_pos)
			if gap < 3.3:
				target_speed = 0.0
			else:
				target_speed = minf(target_speed, 2.0 + (gap - 3.3) * 1.25)

	# Unstick: briefly reverse while steering away if blocked for a while.
	if _reverse_timer > 0.0:
		_reverse_timer -= delta
		target_speed = -4.5
		rotation.y += _reverse_steer * 1.5 * delta
		_steer_visual = lerpf(_steer_visual, _reverse_steer, clampf(delta * 6.0, 0.0, 1.0))
	else:
		if target_speed <= 0.2 and absf(current_speed) < 0.4:
			_stuck_timer += delta
		else:
			_stuck_timer = maxf(0.0, _stuck_timer - delta * 2.0)
		if _stuck_timer > 3.2:
			_stuck_timer = 0.0
			_reverse_timer = 0.9
			_reverse_steer = 1.0 if _rng.randf() < 0.5 else -1.0
		var max_step := max_turn_rate * 0.78 * delta * clampf(absf(current_speed) / 3.5, 0.3, 1.0)
		rotation.y += clampf(yaw_err, -max_step, max_step)
		_steer_visual = lerpf(_steer_visual, clampf(yaw_err * 1.2, -0.6, 0.6), clampf(delta * 8.0, 0.0, 1.0))

	_braking = target_speed < current_speed - 1.5 or current_speed < -0.2
	if current_speed < target_speed:
		current_speed = move_toward(current_speed, target_speed, (9.5 if current_speed >= 0.0 else 7.0) * delta)
	else:
		current_speed = move_toward(current_speed, target_speed, 18.0 * delta)

	var fwd := -global_transform.basis.z
	velocity.x = fwd.x * current_speed
	velocity.z = fwd.z * current_speed
	_apply_gravity(delta)
	var pre_velocity := velocity
	move_and_slide()
	_handle_impacts(pre_velocity)


func _park(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 30.0 * delta)
	velocity.z = move_toward(velocity.z, 0.0, 30.0 * delta)
	current_speed = 0.0
	_braking = false
	_steer_visual = lerpf(_steer_visual, 0.0, clampf(delta * 8.0, 0.0, 1.0))
	_apply_gravity(delta)
	move_and_slide()


func _apply_gravity(delta: float) -> void:
	if is_on_floor():
		velocity.y = -1.0
	else:
		velocity.y -= 24.0 * delta


func _handle_impacts(pre_velocity: Vector3) -> void:
	var count := get_slide_collision_count()
	if count == 0:
		return
	var strongest := 0.0
	for i: int in count:
		var col := get_slide_collision(i)
		var other := col.get_collider()
		if other is Vehicle and mode == "player":
			strongest = maxf(strongest, absf(pre_velocity.dot(col.get_normal())) * 0.6)
		elif other is StaticBody3D:
			strongest = maxf(strongest, absf(pre_velocity.dot(col.get_normal())))
	if strongest > 5.0 and _hit_cooldown <= 0.0:
		_hit_cooldown = 0.45
		if mode == "player":
			current_speed *= 0.55
		elif mode != "parked":
			current_speed *= 0.35
		if game != null:
			game.on_vehicle_impact(self, strongest)


# ---------------------------------------------------------------------------
# AI navigation
# ---------------------------------------------------------------------------

func _update_ai_navigation(delta: float) -> void:
	if mode == "police":
		_ai_repath -= delta
		if _ai_repath <= 0.0:
			_ai_repath = 0.65
			if chase_target != null and is_instance_valid(chase_target):
				var goal := CityWorld.nearest_node(chase_target.global_position)
				if goal != _police_goal_node or (direct_chase and goal != current_node):
					_police_goal_node = goal
					_plan_police_from(current_node)
		if direct_chase and chase_target != null and is_instance_valid(chase_target):
			target_point = chase_target.global_position
		if not direct_chase and route.is_empty():
			return
		if direct_chase:
			return
	else:
		if route.is_empty():
			return

	var to_target := target_point - global_position
	to_target.y = 0.0
	if to_target.length() < 3.4:
		_advance_waypoint()


func _advance_waypoint() -> void:
	if route.is_empty():
		return
	if mode == "traffic":
		var reached: Vector2i = route.pop_front()
		prev_node = current_node
		current_node = reached
		var next := _choose_traffic_next(current_node, prev_node)
		route.append(next)
		_set_ai_target(current_node, next)
	else:
		var reached_p: Vector2i = route.pop_front()
		prev_node = current_node
		current_node = reached_p
		_plan_police_from(current_node)


func _set_ai_target(from_node: Vector2i, to_node: Vector2i) -> void:
	var dir := _dir_between(from_node, to_node)
	var right := Vector3(-dir.z, 0.0, dir.x)
	target_point = CityWorld.grid_pos(to_node) + right * LANE_OFFSET - dir * 3.3
	target_point.y = BASE_Y


func _plan_police_from(from_node: Vector2i) -> void:
	route.clear()
	if chase_target == null or not is_instance_valid(chase_target):
		direct_chase = true
		return
	var goal := CityWorld.nearest_node(chase_target.global_position)
	var path := _find_path(from_node, goal)
	if path.size() > 1:
		for i: int in range(1, path.size()):
			route.append(path[i])
		direct_chase = false
		_set_ai_target(from_node, route[0])
	else:
		direct_chase = true
		target_point = chase_target.global_position


func _choose_traffic_next(node: Vector2i, avoid: Vector2i) -> Vector2i:
	var neighbors := _neighbors(node)
	neighbors.erase(avoid)
	if neighbors.is_empty():
		return avoid
	var straight := node + (node - avoid)
	if neighbors.has(straight) and _rng.randf() < 0.58:
		return straight
	return neighbors[_rng.randi() % neighbors.size()]


func _neighbors(node: Vector2i) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	if node.x > 0:
		result.append(Vector2i(node.x - 1, node.y))
	if node.x < 4:
		result.append(Vector2i(node.x + 1, node.y))
	if node.y > 0:
		result.append(Vector2i(node.x, node.y - 1))
	if node.y < 4:
		result.append(Vector2i(node.x, node.y + 1))
	return result


func _find_path(from_node: Vector2i, to_node: Vector2i) -> Array[Vector2i]:
	var queue: Array[Vector2i] = [from_node]
	var came_from: Dictionary = {from_node: from_node}
	var head := 0
	while head < queue.size():
		var current := queue[head]
		head += 1
		if current == to_node:
			break
		for n: Vector2i in _neighbors(current):
			if not came_from.has(n):
				came_from[n] = current
				queue.append(n)
	if not came_from.has(to_node):
		return []
	var path: Array[Vector2i] = [to_node]
	var cursor := to_node
	while cursor != from_node:
		var parent: Vector2i = came_from[cursor]
		if parent == cursor:
			break
		path.push_front(parent)
		cursor = parent
	return path


func _dir_between(a: Vector2i, b: Vector2i) -> Vector3:
	var delta := CityWorld.grid_pos(b) - CityWorld.grid_pos(a)
	delta.y = 0.0
	return delta.normalized()


func _yaw_for(dir: Vector3) -> float:
	return atan2(-dir.x, -dir.z)


# ---------------------------------------------------------------------------
# Visuals
# ---------------------------------------------------------------------------

func _part(parent: Node3D, node_name: String, size: Vector3, pos: Vector3, material: Material, shadow: bool = true) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.material_override = material
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _std_mat(color: Color, roughness: float = 0.5, metallic: float = 0.0, emission_energy: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	m.metallic = metallic
	if emission_energy > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = emission_energy
	return m


func _build_visuals() -> void:
	_visual = Node3D.new()
	_visual.name = "Visual"
	add_child(_visual)

	var length := 4.25
	var width := 1.92
	var body_h := 0.5
	var cabin_len := 1.95
	var cabin_z := 0.28
	var cabin_h := 0.52
	var roof_y := 1.32
	if style == "van":
		length = 4.85
		width = 2.0
		body_h = 0.68
		cabin_len = 2.95
		cabin_z = 0.42
		cabin_h = 0.62
	elif style == "sport":
		length = 4.3
		width = 1.98
		body_h = 0.43
		cabin_len = 1.75
		cabin_z = 0.42
		cabin_h = 0.45
	elif style == "police":
		length = 4.45
		width = 1.95
		body_h = 0.52
		cabin_len = 2.0
	length = length if style != "van" else 4.85
	width = width if style != "van" else 2.0
	body_h = body_h if style != "van" else 0.68

	var body_mat := _std_mat(body_color, 0.34, 0.35)
	var trim_mat := _std_mat(Color("171a20"), 0.62, 0.25)
	var glass_mat := _std_mat(Color("16283b"), 0.12, 0.45)
	var chrome_mat := _std_mat(Color("c6ccd4"), 0.25, 0.8)
	_tail_mat = _std_mat(Color("ff2a2a"), 0.35, 0.0, 0.6)

	var body_y := 0.58
	var body_top := body_y + body_h * 0.5
	var cabin_y := body_top + cabin_h * 0.5 - 0.03
	roof_y = cabin_y + cabin_h * 0.5

	# Main chassis + subtle lower skirt.
	_part(_visual, "Body", Vector3(width, body_h, length), Vector3(0.0, body_y, 0.0), body_mat)
	_part(_visual, "Skirt", Vector3(width + 0.03, 0.14, length - 0.5), Vector3(0.0, body_y - body_h * 0.5 + 0.03, 0.0), trim_mat)
	# Hood + trunk lips.
	_part(_visual, "HoodLip", Vector3(width - 0.16, 0.06, 0.3), Vector3(0.0, body_top + 0.015, -length * 0.5 + 0.3), body_mat, false)
	_part(_visual, "TrunkLip", Vector3(width - 0.16, 0.06, 0.24), Vector3(0.0, body_top + 0.015, length * 0.5 - 0.25), body_mat, false)

	# Cabin glasshouse + roof + pillars.
	_part(_visual, "CabinGlass", Vector3(width - 0.26, cabin_h, cabin_len), Vector3(0.0, cabin_y, cabin_z), glass_mat)
	_part(_visual, "Roof", Vector3(width - 0.32, 0.085, cabin_len - 0.34), Vector3(0.0, roof_y + 0.035, cabin_z), body_mat)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_part(_visual, "Pillar", Vector3(0.095, cabin_h, 0.14), Vector3(sx * (width * 0.5 - 0.15), cabin_y, cabin_z + sz * (cabin_len * 0.5 - 0.06)), body_mat)
		# B-pillar
		_part(_visual, "PillarMid", Vector3(0.07, cabin_h, 0.11), Vector3(sx * (width * 0.5 - 0.145), cabin_y, cabin_z), body_mat)

	# Bumpers.
	_part(_visual, "BumperFront", Vector3(width + 0.06, 0.22, 0.24), Vector3(0.0, 0.43, -length * 0.5 - 0.05), trim_mat)
	_part(_visual, "BumperRear", Vector3(width + 0.06, 0.22, 0.24), Vector3(0.0, 0.43, length * 0.5 + 0.05), trim_mat)
	_part(_visual, "Grille", Vector3(width * 0.48, 0.13, 0.06), Vector3(0.0, 0.66, -length * 0.5 - 0.03), trim_mat, false)
	_part(_visual, "PlateFront", Vector3(0.42, 0.1, 0.03), Vector3(0.0, 0.43, -length * 0.5 - 0.18), chrome_mat, false)

	# Lights.
	var head_mat := _std_mat(Color("fff1c9"), 0.3, 0.0, 2.4)
	for sx: float in [-1.0, 1.0]:
		_part(_visual, "Headlight", Vector3(0.4, 0.14, 0.08), Vector3(sx * (width * 0.5 - 0.34), 0.67, -length * 0.5 - 0.015), head_mat, false)
		_part(_visual, "Taillight", Vector3(0.38, 0.13, 0.08), Vector3(sx * (width * 0.5 - 0.33), 0.68, length * 0.5 + 0.015), _tail_mat, false)
		# Mirrors.
		_part(_visual, "Mirror", Vector3(0.16, 0.09, 0.12), Vector3(sx * (width * 0.5 + 0.08), body_top + 0.1, -cabin_len * 0.5 + cabin_z + 0.1), body_mat, false)

	# Wheels.
	var wheel_z := length * 0.5 - 0.92
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			var pivot := Node3D.new()
			pivot.name = "WheelPivot"
			pivot.position = Vector3(sx * (width * 0.5 - 0.06), WHEEL_RADIUS, sz * wheel_z)
			_visual.add_child(pivot)
			var spin := Node3D.new()
			pivot.add_child(spin)
			var tire_mesh := CylinderMesh.new()
			tire_mesh.top_radius = WHEEL_RADIUS
			tire_mesh.bottom_radius = WHEEL_RADIUS
			tire_mesh.height = 0.28
			tire_mesh.radial_segments = 12
			var tire := MeshInstance3D.new()
			tire.mesh = tire_mesh
			tire.material_override = trim_mat
			tire.rotation.z = PI * 0.5
			spin.add_child(tire)
			var hub_mesh := CylinderMesh.new()
			hub_mesh.top_radius = 0.19
			hub_mesh.bottom_radius = 0.19
			hub_mesh.height = 0.295
			hub_mesh.radial_segments = 10
			var hub := MeshInstance3D.new()
			hub.mesh = hub_mesh
			hub.material_override = chrome_mat
			hub.rotation.z = PI * 0.5
			spin.add_child(hub)
			_wheel_spins.append(spin)
			if sz < 0.0:
				_front_pivots.append(pivot)

	# Style extras.
	if style == "police":
		_part(_visual, "StripeL", Vector3(0.03, 0.2, length * 0.72), Vector3(-width * 0.5 - 0.008, 0.6, 0.0), _std_mat(Color("1c3f8f"), 0.45))
		_part(_visual, "StripeR", Vector3(0.03, 0.2, length * 0.72), Vector3(width * 0.5 + 0.008, 0.6, 0.0), _std_mat(Color("1c3f8f"), 0.45))
		_part(_visual, "LightBarBase", Vector3(1.1, 0.07, 0.28), Vector3(0.0, roof_y + 0.11, cabin_z - 0.1), trim_mat)
		_siren_red_mat = _std_mat(Color("ff2d3f"), 0.3, 0.0, 0.3)
		_siren_blue_mat = _std_mat(Color("2d6bff"), 0.3, 0.0, 0.3)
		_part(_visual, "SirenRed", Vector3(0.44, 0.12, 0.24), Vector3(-0.28, roof_y + 0.2, cabin_z - 0.1), _siren_red_mat, false)
		_part(_visual, "SirenBlue", Vector3(0.44, 0.12, 0.24), Vector3(0.28, roof_y + 0.2, cabin_z - 0.1), _siren_blue_mat, false)
		_siren_light = OmniLight3D.new()
		_siren_light.light_color = Color("ff3b3b")
		_siren_light.light_energy = 0.0
		_siren_light.omni_range = 9.0
		_siren_light.position = Vector3(0.0, roof_y + 0.5, cabin_z - 0.1)
		_visual.add_child(_siren_light)
	elif style == "taxi":
		var sign_mat := _std_mat(Color("ffd24a"), 0.5, 0.0, 1.1)
		_part(_visual, "TaxiSign", Vector3(0.72, 0.17, 0.26), Vector3(0.0, roof_y + 0.16, cabin_z), sign_mat, false)
		for sx: float in [-1.0, 1.0]:
			_part(_visual, "TaxiStripe", Vector3(0.02, 0.1, length * 0.66), Vector3(sx * (width * 0.5 + 0.006), 0.64, 0.0), trim_mat, false)
	elif style == "sport":
		for sx: float in [-1.0, 1.0]:
			_part(_visual, "HoodStripe", Vector3(0.17, 0.022, length * 0.34), Vector3(sx * 0.21, body_top + 0.03, -length * 0.29), trim_mat, false)
		_part(_visual, "Spoiler", Vector3(width * 0.88, 0.055, 0.3), Vector3(0.0, body_top + 0.23, length * 0.5 - 0.17), trim_mat)
		for sx: float in [-1.0, 1.0]:
			_part(_visual, "SpoilerPost", Vector3(0.07, 0.2, 0.1), Vector3(sx * width * 0.33, body_top + 0.12, length * 0.5 - 0.17), trim_mat)

	# Collision capsule.
	var col := CollisionShape3D.new()
	col.name = "CollisionShape3D"
	var box := BoxShape3D.new()
	box.size = Vector3(width, 1.28, length + 0.1)
	col.shape = box
	col.position = Vector3(0.0, 0.68, 0.0)
	add_child(col)


func _update_visual_state(delta: float) -> void:
	# Wheels.
	for spin: Node3D in _wheel_spins:
		spin.rotation.x -= (current_speed / WHEEL_RADIUS) * delta
	for pivot: Node3D in _front_pivots:
		pivot.rotation.y = _steer_visual * 0.48
	# Brake lights.
	if _tail_mat != null:
		_tail_mat.emission_energy_multiplier = 2.8 if _braking else 0.65
	# Siren.
	if _siren_red_mat != null and _siren_blue_mat != null:
		var active := mode == "police"
		_siren_time += delta * 8.0
		var phase := int(_siren_time) % 2
		_siren_red_mat.emission_energy_multiplier = 3.0 if (active and phase == 0) else 0.25
		_siren_blue_mat.emission_energy_multiplier = 3.0 if (active and phase == 1) else 0.25
		if _siren_light != null:
			_siren_light.light_energy = 2.1 if active else 0.0
			_siren_light.light_color = Color("ff3b3b") if phase == 0 else Color("3a78ff")
	# Slight body roll for cornering feel.
	if _visual != null:
		var roll := -_steer_visual * clampf(absf(current_speed) / top_speed, 0.0, 1.0) * 0.06
		_visual.rotation.z = lerpf(_visual.rotation.z, roll, clampf(delta * 6.0, 0.0, 1.0))
