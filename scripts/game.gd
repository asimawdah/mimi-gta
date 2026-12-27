extends Node3D
## Liberty Blocks sandbox: walk, steal cars, run packages, lose the cops.

const START_POS := Vector3(2.2, 0.08, 12.0)
const ENTER_RANGE := 3.6
const PICKUP_RANGE := 2.4
const POLICE_CAP := 4

var buildings_built: int = 0
var cash: int = 40
var wanted: int = 0
var driving: Vehicle
var _city: CityWorld
var _player: Player
var _hud: GameHud
var _rig: Node3D
var _pitch: Node3D
var _arm: SpringArm3D
var _camera: Camera3D
var _package: Node3D
var _dropoff: Node3D
var _has_package: bool = false
var _pickup_pos: Vector3 = Vector3.ZERO
var _drop_pos: Vector3 = Vector3.ZERO
var _crime_cool: float = 0.0
var _wanted_decay: float = 0.0
var _bust_timer: float = 0.0
var _trauma: float = 0.0
var _rng := RandomNumberGenerator.new()
var _police: Array[Vehicle] = []
var _prompt: String = ""


func _ready() -> void:
	_rng.seed = 20261227
	_ensure_input()
	_setup_world()
	_city = CityWorld.new()
	_city.build(self)
	buildings_built = _city.buildings_built
	_spawn_player()
	_spawn_camera()
	_spawn_parked_cars()
	_spawn_traffic()
	_spawn_pedestrians()
	_hud = GameHud.new()
	_hud.name = "HUD"
	add_child(_hud)
	_new_package_job()
	_hud.flash("Liberty Blocks")
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func on_vehicle_impact(car: Vehicle, strength: float) -> void:
	_trauma = minf(1.0, _trauma + clampf(strength / 28.0, 0.08, 0.45))
	if car == driving:
		_player.apply_hit(strength * 0.35)
	_hit_nearby_peds(car)


func report_crime(stars: int, reason: String) -> void:
	wanted = mini(5, wanted + stars)
	if _crime_cool <= 0.0 or stars > 1:
		_hud.flash(reason)
	_crime_cool = 1.1
	_wanted_decay = 10.0 + float(wanted) * 2.0
	_sync_police()


func _physics_process(delta: float) -> void:
	_crime_cool = maxf(0.0, _crime_cool - delta)
	_update_wanted(delta)
	_update_bust(delta)
	_update_mission()
	_update_prompt()
	if Input.is_action_just_pressed("interact"):
		_try_interact()
	if _player.health <= 0.0:
		_waste()


func _process(delta: float) -> void:
	_follow_camera(delta)
	var speed := driving.speed_kmh() if driving != null else 0.0
	_hud.refresh(cash, _player.health, wanted, speed, driving != null, _objective_text(), _prompt)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var motion := event as InputEventMouseMotion
		_rig.rotate_y(-motion.relative.x * 0.0024)
		_pitch.rotate_x(-motion.relative.y * 0.0022)
		_pitch.rotation.x = clampf(_pitch.rotation.x, deg_to_rad(-55.0), deg_to_rad(18.0))
	elif event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED else Input.MOUSE_MODE_CAPTURED


func _setup_world() -> void:
	var env_node := $WorldEnvironment as WorldEnvironment
	var env := Environment.new()
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color("3d6ea8")
	sky_mat.sky_horizon_color = Color("f0b27a")
	sky_mat.ground_bottom_color = Color("2a3340")
	sky_mat.ground_horizon_color = Color("c9845a")
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.glow_enabled = true
	env.glow_intensity = 0.35
	env.fog_enabled = true
	env.fog_light_color = Color("c9b39a")
	env.fog_density = 0.0018
	env_node.environment = env

	var sun := $Sun as DirectionalLight3D
	sun.rotation_degrees = Vector3(-42.0, 38.0, 0.0)
	sun.light_energy = 1.2
	sun.light_color = Color("ffe1b5")
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 130.0


func _spawn_player() -> void:
	_player = Player.new()
	_player.name = "Player"
	_player.game = self
	add_child(_player)
	_player.global_position = START_POS


func _spawn_camera() -> void:
	_camera = $Camera as Camera3D
	_camera.current = true
	_camera.fov = 68.0
	_rig = Node3D.new()
	_rig.name = "CameraRig"
	_rig.top_level = true
	add_child(_rig)
	_pitch = Node3D.new()
	_pitch.name = "Pitch"
	_pitch.rotation.x = deg_to_rad(-16.0)
	_rig.add_child(_pitch)
	_arm = SpringArm3D.new()
	_arm.name = "Spring"
	_arm.spring_length = 5.2
	_arm.collision_mask = 1
	var shape := SphereShape3D.new()
	shape.radius = 0.22
	_arm.shape = shape
	_pitch.add_child(_arm)
	_camera.reparent(_arm)
	_camera.position = Vector3.ZERO
	_camera.rotation = Vector3.ZERO
	_rig.global_position = START_POS + Vector3(0.0, 1.5, 0.0)
	_arm.add_excluded_object(_player.get_rid())


func _follow_camera(delta: float) -> void:
	var target: Node3D = driving if driving != null else _player
	var height := 1.35 if driving == null else 1.7
	var goal := target.global_position + Vector3.UP * height
	_rig.global_position = _rig.global_position.lerp(goal, 1.0 - exp(-10.0 * delta))
	_arm.spring_length = 7.4 if driving != null else 5.2
	_trauma = maxf(0.0, _trauma - delta * 1.6)
	var shake := _trauma * _trauma
	_camera.h_offset = sin(Time.get_ticks_msec() * 0.04) * shake * 0.18
	_camera.v_offset = cos(Time.get_ticks_msec() * 0.05) * shake * 0.12
	var speed := driving.speed_kmh() if driving != null else 0.0
	_camera.fov = lerpf(_camera.fov, 68.0 + clampf(speed / 18.0, 0.0, 8.0), 1.0 - exp(-4.0 * delta))


func _spawn_parked_cars() -> void:
	var styles := ["sedan", "sport", "van", "taxi"]
	var colors := [Color("d6453d"), Color("2f6fed"), Color("e8e4d8"), Color("f0c14a"), Color("2f9e6b"), Color("7c5cbf")]
	var spots: Array[Dictionary] = [
		{"pos": Vector3(-8.4, 0.0, -28.0), "yaw": PI * 0.5},
		{"pos": Vector3(18.0, 0.0, 3.3), "yaw": 0.0},
		{"pos": Vector3(28.0, 0.0, -18.0), "yaw": 0.0},
		{"pos": Vector3(-28.0, 0.0, 16.0), "yaw": PI},
		{"pos": Vector3(8.4, 0.0, 28.0), "yaw": -PI * 0.5},
		{"pos": Vector3(-42.0, 0.0, -3.3), "yaw": PI},
		{"pos": Vector3(42.0, 0.0, 3.3), "yaw": 0.0},
		{"pos": Vector3(3.3, 0.0, 42.0), "yaw": PI * 0.5},
	]
	for i: int in spots.size():
		var style: String = styles[i % styles.size()]
		_make_vehicle(style, colors[i % colors.size()], false).setup_parked(spots[i]["pos"], spots[i]["yaw"])


func _spawn_traffic() -> void:
	var routes: Array[Array] = [
		[Vector2i(0, 1), Vector2i(1, 1)],
		[Vector2i(2, 0), Vector2i(2, 1)],
		[Vector2i(4, 2), Vector2i(3, 2)],
		[Vector2i(1, 4), Vector2i(1, 3)],
		[Vector2i(3, 3), Vector2i(4, 3)],
		[Vector2i(0, 3), Vector2i(0, 4)],
	]
	var colors := [Color("cfd6de"), Color("3d4c63"), Color("b4533a"), Color("4d7c6b")]
	for i: int in routes.size():
		var car := _make_vehicle("sedan" if i % 2 == 0 else "van", colors[i % colors.size()], false)
		car.setup_traffic(routes[i][0], routes[i][1], 8.0 + float(i % 3))


func _spawn_pedestrians() -> void:
	var spots := CityWorld.sidewalk_spots()
	var shirts := [Color("c45c4a"), Color("3d6ea8"), Color("d9a441"), Color("4f7d4a"), Color("7a5f7d"), Color("d8d2c4")]
	for i: int in 14:
		var ped := Pedestrian.new()
		ped.name = "Ped_%02d" % i
		ped.game = self
		add_child(ped)
		ped.setup(spots, shirts[i % shirts.size()])


func _make_vehicle(style: String, color: Color, police: bool) -> Vehicle:
	var car := Vehicle.new()
	car.style = "police" if police else style
	car.body_color = Color("1d2a4a") if police else color
	car.vehicle_name = "Police" if police else style.capitalize()
	car.is_police = police
	car.game = self
	car.name = "%s_%d" % [car.vehicle_name, get_tree().get_nodes_in_group("vehicles").size()]
	add_child(car)
	car.add_to_group("vehicles")
	return car


func _try_interact() -> void:
	if driving != null:
		_leave_vehicle()
		return
	var car := _nearest_vehicle()
	if car == null:
		return
	_enter_vehicle(car)


func _enter_vehicle(car: Vehicle) -> void:
	var stolen_police := car.is_police
	driving = car
	_player.set_driving(true)
	_player.global_position = car.global_position
	car.enter_player()
	_arm.add_excluded_object(car.get_rid())
	report_crime(2 if stolen_police else 1, "Police car stolen" if stolen_police else "Vehicle stolen")
	_hud.flash(car.vehicle_name)


func _leave_vehicle() -> void:
	var car := driving
	driving = null
	_arm.remove_excluded_object(car.get_rid())
	car.leave_player()
	var side := car.global_transform.basis.x * 2.3
	var exit_pos := car.global_position + side + Vector3(0.0, 0.08, 0.0)
	if not _point_clear(exit_pos):
		exit_pos = car.global_position - side + Vector3(0.0, 0.08, 0.0)
	_player.set_driving(false)
	_player.global_position = exit_pos


func _nearest_vehicle() -> Vehicle:
	var best: Vehicle = null
	var best_d := ENTER_RANGE
	for node: Node in get_tree().get_nodes_in_group("vehicles"):
		var car := node as Vehicle
		if car == null or car == driving:
			continue
		var d := car.global_position.distance_to(_player.global_position)
		if d < best_d:
			best_d = d
			best = car
	return best


func _point_clear(pos: Vector3) -> bool:
	var query := PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 1.4, pos + Vector3.UP * 0.1, 1)
	return get_world_3d().direct_space_state.intersect_ray(query).is_empty()


func _new_package_job() -> void:
	var spots := CityWorld.sidewalk_spots()
	_pickup_pos = spots[_rng.randi() % spots.size()]
	_drop_pos = spots[_rng.randi() % spots.size()]
	while _drop_pos.distance_to(_pickup_pos) < 36.0:
		_drop_pos = spots[_rng.randi() % spots.size()]
	_has_package = false
	_set_marker("Package", _pickup_pos, Color("f0c14a"), true)
	_set_marker("Dropoff", _drop_pos, Color("34d399"), false)


func _set_marker(marker_name: String, pos: Vector3, color: Color, pickup: bool) -> void:
	var marker := _package if pickup else _dropoff
	if marker == null:
		marker = MeshInstance3D.new()
		marker.name = marker_name
		var mesh := CylinderMesh.new()
		mesh.top_radius = 0.55
		mesh.bottom_radius = 0.55
		mesh.height = 1.6
		(marker as MeshInstance3D).mesh = mesh
		var mat := StandardMaterial3D.new()
		mat.albedo_color = color
		mat.emission_enabled = true
		mat.emission = color
		mat.emission_energy_multiplier = 1.6
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color.a = 0.72
		(marker as MeshInstance3D).material_override = mat
		add_child(marker)
		if pickup:
			_package = marker
		else:
			_dropoff = marker
	marker.global_position = pos + Vector3(0.0, 0.9, 0.0)
	marker.visible = pickup or _has_package


func _update_mission() -> void:
	if _package != null:
		_package.rotate_y(0.03)
	if _dropoff != null:
		_dropoff.rotate_y(-0.03)
		_dropoff.visible = _has_package
	var pos: Vector3 = driving.global_position if driving != null else _player.global_position
	if not _has_package and pos.distance_to(_pickup_pos) < PICKUP_RANGE:
		_has_package = true
		_package.visible = false
		_dropoff.visible = true
		_hud.flash("Package collected")
	elif _has_package and pos.distance_to(_drop_pos) < PICKUP_RANGE:
		var pay := 180 + wanted * 40
		cash += pay
		_hud.flash("Delivered  +$%d" % pay)
		_new_package_job()


func _update_prompt() -> void:
	_prompt = ""
	if driving != null:
		_prompt = "F  leave vehicle"
		return
	if _nearest_vehicle() != null:
		_prompt = "F  steal vehicle"
	elif not _has_package and _player.global_position.distance_to(_pickup_pos) < 4.0:
		_prompt = "Walk into the gold marker"
	elif _has_package and _player.global_position.distance_to(_drop_pos) < 4.0:
		_prompt = "Deliver the package"


func _objective_text() -> String:
	if _has_package:
		return "Deliver the package to the green marker"
	return "Pick up the package at the gold marker"


func _update_wanted(delta: float) -> void:
	if wanted <= 0:
		_clear_police()
		return
	_wanted_decay -= delta
	if _wanted_decay <= 0.0 and not _police_near(22.0):
		wanted -= 1
		_wanted_decay = 8.0
		_hud.flash("Wanted down")
		_sync_police()
	_sync_police()
	_hit_nearby_peds_from_player_car()


func _sync_police() -> void:
	var need := mini(POLICE_CAP, wanted)
	_police = _police.filter(func(car: Vehicle) -> bool: return is_instance_valid(car))
	while _police.size() > need:
		var extra: Vehicle = _police.pop_back()
		extra.queue_free()
	while _police.size() < need:
		var node := CityWorld.nearest_node(_player.global_position)
		var spawn := Vector2i(clampi(node.x + (1 if _rng.randf() > 0.5 else -1), 0, 4), node.y)
		var car := _make_vehicle("police", Color("1d2a4a"), true)
		car.setup_police(spawn, driving if driving != null else _player)
		_police.append(car)
	var chase: Node3D = driving if driving != null else _player
	for car: Vehicle in _police:
		car.chase_target = chase


func _clear_police() -> void:
	for car: Vehicle in _police:
		if is_instance_valid(car):
			car.queue_free()
	_police.clear()


func _police_near(radius: float) -> bool:
	var pos: Vector3 = driving.global_position if driving != null else _player.global_position
	for car: Vehicle in _police:
		if is_instance_valid(car) and car.global_position.distance_to(pos) < radius:
			return true
	return false


func _update_bust(delta: float) -> void:
	if wanted <= 0:
		_bust_timer = 0.0
		return
	var pos: Vector3 = driving.global_position if driving != null else _player.global_position
	var slow := true
	if driving != null:
		slow = driving.speed_kmh() < 12.0
	elif _player.planar_speed() > 2.2:
		slow = false
	if slow and _police_near(5.0):
		_bust_timer += delta
		if _bust_timer > 1.35:
			_bust()
	else:
		_bust_timer = 0.0
	if pos.y < -4.0:
		_waste()


func _bust() -> void:
	cash = maxi(0, cash - 80)
	wanted = 0
	_bust_timer = 0.0
	_clear_police()
	if driving != null:
		_leave_vehicle()
	_player.respawn_at(START_POS)
	_hud.flash("Busted  -$80")


func _waste() -> void:
	cash = maxi(0, cash - 50)
	wanted = 0
	_clear_police()
	if driving != null:
		driving.leave_player()
		driving = null
	_player.respawn_at(START_POS)
	_hud.flash("Wasted  -$50")


func _hit_nearby_peds(car: Vehicle) -> void:
	if absf(car.current_speed) < 5.0:
		return
	for node: Node in get_tree().get_nodes_in_group("pedestrians"):
		var ped := node as Pedestrian
		if ped != null and ped.global_position.distance_to(car.global_position) < 2.6:
			ped.knock_down(car.global_position)


func _hit_nearby_peds_from_player_car() -> void:
	if driving != null:
		_hit_nearby_peds(driving)


func _ensure_input() -> void:
	_bind_keys("accelerate", [KEY_W, KEY_UP])
	_bind_keys("brake", [KEY_S, KEY_DOWN])
	_bind_keys("steer_left", [KEY_A, KEY_LEFT])
	_bind_keys("steer_right", [KEY_D, KEY_RIGHT])
	_bind_keys("handbrake", [KEY_SPACE])
	_bind_keys("sprint", [KEY_SHIFT])
	_bind_keys("interact", [KEY_F, KEY_E])
	_bind_joy_axis("steer_left", JOY_AXIS_LEFT_X, -1.0)
	_bind_joy_axis("steer_right", JOY_AXIS_LEFT_X, 1.0)
	_bind_joy_axis("accelerate", JOY_AXIS_TRIGGER_RIGHT, 1.0)
	_bind_joy_axis("brake", JOY_AXIS_TRIGGER_LEFT, 1.0)
	_bind_joy_button("handbrake", JOY_BUTTON_A)
	_bind_joy_button("interact", JOY_BUTTON_X)
	_bind_joy_button("sprint", JOY_BUTTON_LEFT_STICK)


func _bind_keys(action: String, keys: Array[Key]) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	for key: Key in keys:
		var ev := InputEventKey.new()
		ev.physical_keycode = key
		if not InputMap.action_has_event(action, ev):
			InputMap.action_add_event(action, ev)


func _bind_joy_button(action: String, button: JoyButton) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	var ev := InputEventJoypadButton.new()
	ev.button_index = button
	if not InputMap.action_has_event(action, ev):
		InputMap.action_add_event(action, ev)


func _bind_joy_axis(action: String, axis: JoyAxis, value: float) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	var ev := InputEventJoypadMotion.new()
	ev.axis = axis
	ev.axis_value = value
	if not InputMap.action_has_event(action, ev):
		InputMap.action_add_event(action, ev)
