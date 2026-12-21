extends SceneTree

var failures := 0

func _initialize() -> void:
	call_deferred("run_tests")

func check(condition: bool, message: String) -> void:
	if not condition:
		push_error("FAIL: " + message)
		failures += 1

func run_tests() -> void:
	check(ClassDB.class_exists("FlexVehicle"), "native extension must load")
	if not ClassDB.class_exists("FlexVehicle"):
		quit(1)
		return
	var vehicle = ClassDB.instantiate("FlexVehicle")
	check(vehicle.positions().size() == 20, "vehicle has frame, wheels and crush nodes")
	vehicle.reset(Vector3(20, 0, -30))
	var start: PackedVector3Array = vehicle.positions()
	vehicle.set_controls(0, 1, 0)
	for i in 240:
		vehicle.advance(1.0 / 60.0)
	var moved: PackedVector3Array = vehicle.positions()
	print("Drive test: ", start[0], " -> ", moved[0], " speed=", vehicle.speed())
	check(moved[0].z > start[0].z + 1.0, "throttle moves the chassis forward")
	var moving_speed: float = vehicle.speed()
	vehicle.set_controls(0, 0, 1)
	for i in 120:
		vehicle.advance(1.0 / 60.0)
	check(vehicle.speed() < moving_speed, "braking reduces speed")
	vehicle.reset(Vector3(0, 0, -8))
	vehicle.set_controls(0, 1, 0)
	for i in 1200:
		vehicle.advance(1.0 / 60.0)
	print("Crash test: damage=", vehicle.damage(), " position=", vehicle.positions()[0])
	check(vehicle.damage() > 0.001, "wall impact permanently deforms beams")
	vehicle.reset(Vector3(0, 0, -8))
	check(vehicle.damage() == 0, "reset repairs damage")
	var scene = load("res://main.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	if not scene.has_method("start_solo"):
		push_error("Main game script failed to load")
		quit(1)
		return
	scene.start_solo()
	await process_frame
	check(scene.cars.size() == 1, "solo game creates car")
	if scene.cars.size() == 1:
		var frame = scene.cars[1]
		scene._physics_process(1.0 / 60.0)
		check(frame.view.points.size() == 20, "vehicle view receives physics nodes")
		check(frame.view.points[0].distance_to(frame.sim.positions()[0]) < 0.001, "mesh nodes follow simulation")
		var start_node: Vector3 = frame.sim.positions()[0]
		scene.touch_controls.forward = true
		for i in 180: scene._physics_process(1.0 / 60.0)
		scene.touch_controls.forward = false
		check(frame.sim.positions()[0].distance_to(start_node) > 1.0, "game input drives the simulated car")
		check(frame.view.points[0].distance_to(frame.sim.positions()[0]) < 0.001, "view updates while driving")
		scene.toggle_inspection()
		check(scene.inspecting and scene.inspection_label.visible, "damage inspector opens")
		scene._process(1.0 / 60.0)
		check("FAILED BEAMS" in scene.inspection_label.text, "inspector reports real beam failures")
		scene.toggle_inspection()
		check(not scene.inspecting and not scene.inspection_label.visible, "damage inspector closes")
		scene.toggle_camera()
		check(scene.first_person and frame.view.mesh_instance.visible, "cockpit keeps the detailed interior visible")
		scene.toggle_headlights()
		check(frame.view.headlights, "headlights toggle")
		scene.toggle_pause()
		check(scene.paused and scene.pause_menu.visible, "pause menu opens")
		var paused_node: Vector3 = frame.sim.positions()[0]
		scene._physics_process(1.0 / 60.0)
		check(frame.sim.positions()[0].distance_to(paused_node) < 0.001, "solo simulation pauses")
		scene.toggle_pause()
		scene.reset_local_car()
		check(frame.sim.damage() == 0, "game repair resets damage")
	scene.leave_game()
	scene.select_map(1)
	check(scene.selected_map == 1, "off-road map selection")
	scene.start_solo()
	await process_frame
	check(scene.cars.size() == 1, "off-road game starts")
	scene.leave_game()
	scene.queue_free()
	await process_frame
	if failures == 0: print("FlexDrive smoke tests passed")
	quit(1 if failures else 0)
