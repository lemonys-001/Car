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
	check(vehicle.positions().size() == 12, "vehicle has eight chassis and four wheel nodes")
	# Synthetic front-corner displacement validates the actual native vertex
	# mapping, normal transformation and locality independent of GPU rendering.
	var mesh_arrays := []
	mesh_arrays.resize(Mesh.ARRAY_MAX)
	mesh_arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(0.0, 0.8, -1.4), Vector3(0.65, 0.8, 1.4), Vector3(-0.65, 0.8, 1.4)])
	mesh_arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.UP, Vector3.UP, Vector3.UP])
	mesh_arrays[Mesh.ARRAY_TANGENT] = PackedFloat32Array([1,0,0,1, 1,0,0,1, 1,0,0,1])
	var offsets := PackedVector3Array()
	offsets.resize(8)
	offsets[3] = Vector3(0, -0.25, -0.4)
	offsets[7] = Vector3(0, -0.25, -0.4)
	var deformed: Array = vehicle.deform_surface(mesh_arrays, offsets)
	var deformed_vertices: PackedVector3Array = deformed[Mesh.ARRAY_VERTEX]
	var original_vertices: PackedVector3Array = mesh_arrays[Mesh.ARRAY_VERTEX]
	check(deformed_vertices[1].distance_to(original_vertices[1]) > 0.25, "front impact moves corresponding vertices")
	check(deformed_vertices[0].distance_to(original_vertices[0]) < 0.01, "front impact remains localized")
	check(deformed_vertices[2].distance_to(original_vertices[2]) < deformed_vertices[1].distance_to(original_vertices[1]) * 0.1, "opposite side is less deformed")
	var updated_normals: PackedVector3Array = deformed[Mesh.ARRAY_NORMAL]
	check(updated_normals[1].distance_to(Vector3.UP) > 0.01 and absf(updated_normals[1].length() - 1.0) < 0.001, "normals follow deformation Jacobian")
	check(original_vertices[1] == Vector3(0.65, 0.8, 1.4), "source mesh remains unchanged")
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
	check(scene.menu.current_page == "PLAY", "new menu opens on play")
	scene.menu.show_page("GARAGE")
	check(scene.menu.current_page == "GARAGE" and scene.menu.pages.GARAGE.visible, "garage navigation works")
	var preset: OptionButton = scene.menu.pages.GARAGE.find_child("PhysicsPreset", true, false)
	check(preset != null, "garage has a physics preset selector")
	if preset != null:
		preset.item_selected.emit(1)
		check(scene.selected_vehicle == 1, "preset selection changes gameplay configuration")
		preset.item_selected.emit(0)
	scene.menu.show_page("MULTIPLAYER")
	check(scene.menu.pages.MULTIPLAYER.visible and scene.address != null, "multiplayer page contains LAN controls")
	scene.menu.show_page("SETTINGS")
	check(scene.menu.pages.SETTINGS.visible, "settings page opens")
	scene.menu.show_page("PLAY")
	scene.start_solo()
	await process_frame
	check(scene.cars.size() == 1, "solo game creates car")
	if scene.cars.size() == 1:
		var frame = scene.cars[1]
		scene._physics_process(1.0 / 60.0)
		check(frame.view.points.size() == 12, "vehicle view receives physics nodes")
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
		check(scene.first_person and frame.view.mesh_instance.visible, "first-person camera toggle")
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
