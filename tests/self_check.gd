extends SceneTree
## Headless check that Liberty Blocks boots into a playable sandbox.


func _initialize() -> void:
	var err := change_scene_to_file("res://main.tscn")
	if err != OK:
		_fail("could not load main.tscn (%s)" % err)
		return
	await process_frame
	await process_frame
	await physics_frame
	await physics_frame

	var game := current_scene
	if game == null:
		_fail("main scene missing")
		return
	if not game.has_method("on_vehicle_impact"):
		_fail("game loop is not attached")
		return

	var player := game.get_node_or_null("Player") as CharacterBody3D
	if player == null:
		_fail("player missing")
		return
	if absf(player.global_position.x) > 4.6:
		_fail("player spawned off the starting road")
		return
	if game.get_node_or_null("HUD") == null:
		_fail("HUD missing")
		return
	if game.get_tree().get_nodes_in_group("vehicles").size() < 6:
		_fail("expected parked and traffic cars")
		return
	if game.get_tree().get_nodes_in_group("pedestrians").size() < 8:
		_fail("expected sidewalk pedestrians")
		return
	for action: String in ["accelerate", "brake", "steer_left", "steer_right", "handbrake", "interact", "sprint"]:
		if not InputMap.has_action(action):
			_fail("missing input action %s" % action)
			return

	var start := player.global_position
	Input.action_press("accelerate")
	for _i: int in 24:
		await physics_frame
	Input.action_release("accelerate")
	var moved := Vector2(player.global_position.x - start.x, player.global_position.z - start.z).length()
	if moved < 0.4:
		_fail("player did not walk forward (moved %.2f)" % moved)
		return

	print("SELF_CHECK_OK buildings=%s vehicles=%s peds=%s moved=%.2f" % [
		game.get("buildings_built"),
		game.get_tree().get_nodes_in_group("vehicles").size(),
		game.get_tree().get_nodes_in_group("pedestrians").size(),
		moved,
	])
	quit(0)


func _fail(msg: String) -> void:
	push_error("SELF_CHECK_FAIL: " + msg)
	quit(1)
