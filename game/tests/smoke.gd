extends SceneTree

var failures := 0

func _initialize() -> void:
	call_deferred("run_tests")

func check(condition: bool, message: String) -> void:
	if not condition:
		push_error("FAIL: " + message)
		failures += 1

func offsets_from_simulation(p: PackedVector3Array) -> PackedVector3Array:
	var f: Vector3 = (p[2] + p[3] - p[0] - p[1]).normalized()
	var right: Vector3 = (p[1] + p[3] - p[0] - p[2]).normalized()
	var basis := Basis(right, f.cross(right).normalized(), f).orthonormalized()
	var origin: Vector3 = (p[0] + p[1] + p[2] + p[3]) / 4.0 - basis.y * 0.72
	var result := PackedVector3Array()
	for i in 8:
		var rest := Vector3(0.72 if i % 2 else -0.72, 0.72 + 0.65 * (i >> 2), 1.45 if i % 4 >= 2 else -1.45)
		result.append(basis.inverse() * (p[i] - origin) - rest)
	for i in 8:
		var end := i >> 2
		var layer := (i % 4) >> 1
		var side := i % 2
		var rest := Vector3(0.6192 if side else -0.6192, 0.84 + 0.65 * layer, 2.02 if end else -2.02)
		result.append(basis.inverse() * (p[12 + i] - origin) - rest)
	return result

func test_real_impacts() -> void:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	var samples := PackedVector3Array([Vector3(0.3, 1.0, 1.98), Vector3(0.3, 1.0, -1.98), Vector3(0.68, 1.0, 0), Vector3(-0.68, 1.0, 0)])
	arrays[Mesh.ARRAY_VERTEX] = samples
	for direction in [-1, 1, 0]:
		var sim = ClassDB.instantiate("FlexVehicle")
		var spawn := Vector3(0, 0, 20.5) if direction == 1 else (Vector3(0, 0, 28.5) if direction == -1 else Vector3(10.2, 0, -7))
		sim.reset(spawn)
		for i in 120: sim.advance(1.0 / 60.0)
		var impulse := Vector3(0, 0, 916.0 * 16.0 * direction) if direction != 0 else Vector3(916.0 * 16.0, 0, 0)
		sim.apply_impulse(impulse)
		for i in 180: sim.advance(1.0 / 60.0)
		check(sim.damage() > 0.001, "actual impact causes structural damage")
		var changed: PackedVector3Array = sim.deform_surface(arrays, offsets_from_simulation(sim.positions()))[Mesh.ARRAY_VERTEX]
		var front := changed[0].distance_to(samples[0])
		var rear := changed[1].distance_to(samples[1])
		var side := maxf(changed[2].distance_to(samples[2]), changed[3].distance_to(samples[3]))
		if direction == 1: check(front > 0.05 and front > rear * 1.5, "front crash actually moves front mesh more than rear")
		elif direction == -1: check(rear > 0.05 and rear > front * 1.5, "rear crash actually moves rear mesh more than front")
		else: check(side > 0.001, "side impact changes actual side mesh vertices")
		sim.reset(spawn)
		var repaired: PackedVector3Array = sim.deform_surface(arrays, offsets_from_simulation(sim.positions()))[Mesh.ARRAY_VERTEX]
		for i in samples.size(): check(repaired[i].distance_to(samples[i]) < 0.0001, "repair restores undamaged mapped vertices")

func run_tests() -> void:
	check(ClassDB.class_exists("FlexVehicle"), "native extension must load")
	if not ClassDB.class_exists("FlexVehicle"):
		quit(1)
		return
	test_real_impacts()
	var vehicle = ClassDB.instantiate("FlexVehicle")
	check(vehicle.positions().size() == 20, "vehicle has frame, wheel and crush-zone nodes")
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
	check(vehicle.attachment_group(0) == [0, 12] and vehicle.attachment_group(1) == [0, 12], "native attachment groups reset intact")
	vehicle.set_abs_enabled(true)
	vehicle.set_handbrake(1.0)
	vehicle.advance(1.0 / 60.0)
	check(is_finite(vehicle.wheel_slip_ratio(0)), "native tire slip is available")
	vehicle.set_handbrake(0.0)
	# Real native beam-failure events carry their original substep state and
	# are drained exactly once; these events do not yet detach a visual part.
	vehicle.reset(Vector3(0, 0, 21.5))
	vehicle.apply_impulse(Vector3(0, 0, 916.0 * 80.0))
	for i in 180: vehicle.advance(1.0 / 60.0)
	var fractures: Array = vehicle.take_fractures()
	check(fractures.size() > 0 and fractures.size() == vehicle.broken_beams(), "native fracture events match actual failed beams")
	for event in fractures:
		check(event.has("beam") and event.has("region") and event.has("position_a") and event.has("velocity_b"), "fracture event contains beam and endpoint state")
		check(event.position_a is Vector3 and event.velocity_b is Vector3 and event.position_a.is_finite() and event.velocity_b.is_finite(), "fracture event carries finite world-space data")
	check(vehicle.take_fractures().is_empty(), "fracture events drain once")
	vehicle.reset(Vector3(0, 0, -8))
	check(vehicle.take_fractures().is_empty(), "repair clears fracture events")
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
	for kind in [0, 1, 2]:
		var card: Button = scene.menu.pages.GARAGE.find_child("VehicleCard%d" % kind, true, false)
		check(card != null, "vehicle card %d exists" % kind)
		if card != null:
			card.pressed.emit()
			check(scene.selected_vehicle == kind, "vehicle card selects native variant")
	scene.menu.select_vehicle(0)
	scene.menu.show_page("MULTIPLAYER")
	check(scene.menu.pages.MULTIPLAYER.visible and scene.address != null, "multiplayer page contains LAN controls")
	scene.menu.show_page("SETTINGS")
	check(scene.menu.pages.SETTINGS.visible, "settings page opens")
	var abs_setting: CheckButton = scene.menu.pages.SETTINGS.find_child("ABSSetting", true, false)
	check(abs_setting != null, "ABS setting exists")
	if abs_setting != null:
		abs_setting.button_pressed = false
		check(not scene.abs_enabled, "ABS can be disabled")
		abs_setting.button_pressed = true
		check(scene.abs_enabled, "ABS can be enabled")
	var lighting: OptionButton = scene.menu.pages.SETTINGS.find_child("LightingPreset", true, false)
	check(lighting != null, "lighting selector exists")
	if lighting != null:
		lighting.item_selected.emit(1)
		check(scene.lighting_preset == 1, "overcast lighting selected")
		lighting.item_selected.emit(0)
		check(scene.lighting_preset == 0, "clear lighting selected")
	scene.menu.show_page("PLAY")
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
