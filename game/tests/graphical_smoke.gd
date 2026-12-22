extends SceneTree

var failures := 0

func _initialize() -> void:
	call_deferred("run_test")

func check(condition: bool, message: String) -> void:
	if not condition:
		push_error("GRAPHICS TEST: " + message)
		failures += 1

func capture(name: String) -> void:
	var directory := OS.get_environment("FLEXDRIVE_SHOTS_DIR")
	if directory.is_empty(): return
	await RenderingServer.frame_post_draw
	var image: Image = root.get_texture().get_image()
	check(not image.is_empty() and image.save_png(directory.path_join(name + ".png")) == OK, "saved " + name + " screenshot")

func run_test() -> void:
	check(DisplayServer.get_name() != "headless", "a real display server is required")
	check(ClassDB.class_exists("FlexVehicle"), "native extension loaded")
	var scene = load("res://main.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	await capture("01-main-menu")
	check(scene.menu.current_page == "PLAY", "redesigned main navigation opens")
	check(is_instance_valid(scene.menu.preview.model), "live showcase loads the actual sedan")
	scene.menu.show_page("GARAGE")
	await process_frame
	check(scene.menu.pages.GARAGE.visible, "garage is displayed")
	if is_instance_valid(scene.menu.preview.model):
		var preview_before: float = scene.menu.preview.model.rotation.y
		var press := InputEventMouseButton.new()
		press.button_index = MOUSE_BUTTON_LEFT
		press.pressed = true
		scene.menu.preview.handle_input(press)
		var move := InputEventMouseMotion.new()
		move.relative = Vector2(70, 0)
		scene.menu.preview.handle_input(move)
		press = InputEventMouseButton.new()
		press.button_index = MOUSE_BUTTON_LEFT
		press.pressed = false
		scene.menu.preview.handle_input(press)
		check(absf(scene.menu.preview.model.rotation.y - preview_before) > 0.4, "drag rotates the actual showcase vehicle")
	await capture("00-garage")
	for kind in [1, 2]:
		scene.menu.select_vehicle(kind)
		await process_frame
		check(scene.selected_vehicle == kind and is_instance_valid(scene.menu.preview.model), "distinct model selected in garage")
		await capture("09-coupe-showroom" if kind == 1 else "10-pickup-showroom")
	scene.menu.select_vehicle(0)
	scene.menu.show_page("PLAY")
	if not scene.has_method("start_solo"):
		push_error("GRAPHICS TEST: main script did not load")
		quit(1)
		return
	scene.start_solo()
	if not scene.cars.has(1):
		push_error("GRAPHICS TEST: vehicle did not spawn")
		quit(1)
		return
	var car = scene.cars[1]
	check(car.view.draw_enabled, "3D vehicle rendering is enabled")
	# Low graphics preset is used to make this reproducible on software renderers.
	scene.sun.shadow_enabled = false
	car.sim.set_quality(0)
	# Explicitly settle the native simulation, then inspect the actual drawn
	# imported model instead of only measuring freshly spawned node positions.
	for i in 180: car.sim.advance(1.0 / 60.0)
	car.view.set_state(car.sim.positions(), true, car.sim.velocities())
	car.view._process(0.0)
	var start: Vector3 = car.sim.positions()[0]
	await process_frame
	check(car.view.mesh_instance.get_child_count() > 20, "detailed sedan body and interior parts loaded")
	check(car.view.deform_parts.size() > 20, "one imported body made from detailed original surfaces")
	var body_roots := 0
	for child in car.view.get_children():
		if child == car.view.mesh_instance: body_roots += 1
	check(body_roots == 1, "exactly one imported body root per vehicle")
	for node in car.view.find_children("*", "MeshInstance3D", true, false):
		check(not (node.mesh is ImmediateMesh) and not (node.mesh is CylinderMesh), "no primitive jelly chassis or cylinder wheels")
	for wheel in car.view.wheel_instances:
		check(wheel.get_child_count() > 0, "each wheel contains imported model geometry")
	var initial_body_origin: Vector3 = car.view.mesh_instance.global_position
	car.view._process(0.0)
	check(car.view.mesh_instance.global_transform.basis.y.dot(Vector3.UP) > 0.98, "settled imported car is upright")
	var body_inverse: Transform3D = car.view.mesh_instance.global_transform.affine_inverse()
	for i in 4:
		var local_wheel: Vector3 = body_inverse * car.view.wheel_instances[i].global_position
		var source_pivot := Vector3(0.714 if i % 2 else -0.714, 0.303, 1.253 if i >= 2 else -1.253)
		check(local_wheel.distance_to(source_pivot) < 0.16, "settled tyre is centered on its imported wheel arch")
		check(car.view.wheel_instances[i].global_position.y > 0.25 and car.view.wheel_instances[i].global_position.y < 0.45, "settled tyre has sensible ground clearance")
		var wheel_offset: Vector3 = car.view.wheel_instances[i].global_position - car.view.points[8 + i]
		check(wheel_offset.length() > 0.15 and wheel_offset.length() < 0.6, "wheel aligns to source arch with calibrated solver offset")
	await capture("02-driving-hud")
	# Capture actual scene from front and rear, without replacing the orbit mode.
	scene.set_process(false)
	var center: Vector3 = car.view.center() + Vector3.UP * 0.6
	var front: Vector3 = car.view.forward()
	var right := Vector3(front.z, 0, -front.x).normalized()
	scene.camera.position = center + front * 4.6 + right * 2.9 + Vector3.UP * 1.5
	scene.camera.look_at(center)
	await capture("03-front-three-quarter")
	scene.camera.position = center - front * 5.0 - right * 2.6 + Vector3.UP * 1.5
	scene.camera.look_at(center)
	await capture("04-rear-three-quarter")
	scene.set_process(true)
	# Render the actual landscape touch overlay on the desktop renderer; this
	# is not represented as an Android device or touchscreen verification.
	scene.mobile_controls.set_active(true)
	# Measure over the entire drive, including these manually advanced ticks.
	# On fast runners the car may already hit the wall before the later
	# frame-driven loop starts; sampling only that loop made it vacuous.
	var initial_wheel_angle: float = car.view.wheel_angle
	var initial_gap: float = car.sim.positions()[0].y - car.sim.positions()[8].y
	var max_gap_change := 0.0
	var wheel_rotated := false
	scene.touch_controls.forward = true
	for i in 75:
		scene._physics_process(1.0 / 60.0)
		car.view._process(1.0 / 60.0)
		var positions: PackedVector3Array = car.sim.positions()
		max_gap_change = maxf(max_gap_change, absf(positions[0].y - positions[8].y - initial_gap))
		wheel_rotated = wheel_rotated or absf(car.view.wheel_angle - initial_wheel_angle) > 0.05
	car.view._process(0.1)
	scene._process(0.1)
	await capture("06-simulated-mobile-landscape")
	scene.touch_controls.forward = false
	scene.mobile_controls.set_active(false)
	var initial_positions: PackedVector3Array = car.sim.positions().duplicate()
	var initial_span: float = initial_positions[0].distance_to(initial_positions[7])
	scene.touch_controls.forward = true
	var deadline := Time.get_ticks_msec() + 12000
	while car.sim.damage() <= 0.025 and Time.get_ticks_msec() < deadline:
		await process_frame
		var positions: PackedVector3Array = car.sim.positions()
		max_gap_change = maxf(max_gap_change, absf(positions[0].y - positions[8].y - initial_gap))
		wheel_rotated = wheel_rotated or absf(car.view.wheel_angle - initial_wheel_angle) > 0.05
	scene.touch_controls.forward = false
	check(car.sim.positions()[0].distance_to(start) > 1.0, "driving input moved the vehicle")
	check(car.sim.damage() > 0.025, "wall crash produced appreciable damage")
	check(wheel_rotated, "wheel rotation follows driving")
	check(max_gap_change > 0.01, "wheel suspension moves relative to the chassis")
	# Force an update to inspect the imported mesh data, not only frame nodes.
	car.view.set_damage(car.sim.damage())
	car.view._process(0.2)
	check(car.view.deformation_active, "crash activates imported mesh deformation")
	var moved_vertices := 0
	var max_vertex_change := 0.0
	for part in car.view.deform_parts:
		var original: PackedVector3Array = part.source.arrays[Mesh.ARRAY_VERTEX]
		var current: PackedVector3Array = part.instance.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		check(part.instance.mesh.surface_get_material(0) == part.source.material, "original material retained")
		for i in original.size():
			var change := original[i].distance_to(current[i])
			if change > 0.0001: moved_vertices += 1
			max_vertex_change = maxf(max_vertex_change, change)
	print("Imported vertices changed: ", moved_vertices, "; largest displacement: ", max_vertex_change)
	check(moved_vertices > 100 and max_vertex_change > 0.0003, "actual crash changes detailed imported vertices")
	# Frame the actual damaged vehicle closely for inspection; no substitute
	# geometry or staged damage is introduced for this screenshot.
	scene.set_process(false)
	center = car.view.center() + Vector3.UP * 0.6
	front = car.view.forward()
	right = Vector3(front.z, 0, -front.x).normalized()
	# Stay on the vehicle side of the impact wall instead of placing the
	# camera behind it, which would produce a screenshot of the wall only.
	scene.camera.position = center - front * 1.5 + right * 5.5 + Vector3.UP * 2.0
	scene.camera.look_at(center)
	await capture("05-crash-site")
	scene.set_process(true)
	scene.toggle_inspection()
	scene._process(1.0 / 60.0)
	check(scene.inspecting and scene.inspection_label.visible, "damage inspection opens")
	await process_frame
	check("FAILED BEAMS" in scene.inspection_label.text, "damage inspector reports beam state")
	check(car.view.mesh_instance.global_position.distance_to(initial_body_origin) > 1.0, "imported model follows simulated frame")
	await RenderingServer.frame_post_draw
	var image: Image = root.get_texture().get_image()
	check(not image.is_empty(), "framebuffer is readable")
	if not image.is_empty():
		var min_luma := 1.0
		var max_luma := 0.0
		for y in range(0, image.get_height(), maxi(1, int(image.get_height() / 24.0))):
			for x in range(0, image.get_width(), maxi(1, int(image.get_width() / 24.0))):
				var luma: float = image.get_pixel(x, y).get_luminance()
				min_luma = minf(min_luma, luma)
				max_luma = maxf(max_luma, luma)
		check(max_luma - min_luma > 0.05, "rendered frame is not blank")
		var screenshot := OS.get_environment("FLEXDRIVE_SCREENSHOT")
		if not screenshot.is_empty(): check(image.save_png(screenshot) == OK, "screenshot saved")
	var damage_after_impact: float = car.sim.damage()
	await create_timer(0.3).timeout
	check(car.sim.damage() >= damage_after_impact - 0.00001, "damage persists without repair")
	var damaged_positions: PackedVector3Array = car.sim.positions()
	var max_span_change := 0.0
	for a in range(8):
		for b in range(a + 1, 8):
			max_span_change = maxf(max_span_change, absf(initial_positions[a].distance_to(initial_positions[b]) - damaged_positions[a].distance_to(damaged_positions[b])))
	print("Maximum frame span change after impact: ", max_span_change)
	check(max_span_change > 0.0003, "impact changes the simulated frame geometry")
	scene.reset_local_car()
	await process_frame
	check(car.sim.damage() == 0.0 and car.sim.broken_beams() == 0, "repair restores beam state")
	car.view.set_damage(0.0)
	car.view._process(0.2)
	check(not car.view.deformation_active, "repair clears visual deformation")
	for part in car.view.deform_parts:
		check(part.instance.mesh == part.source.mesh, "repair restores original imported mesh")
	var repaired_span: float = car.sim.positions()[0].distance_to(car.sim.positions()[7])
	check(absf(repaired_span - initial_span) < 0.08, "repair restores frame geometry")
	# Two reproducible real native collisions, followed by a physical reverse
	# impulse to clear the wall for a readable, unobstructed screenshot.
	scene.set_physics_process(false)
	scene.set_process(false)
	for impact in ["front", "side"]:
		var spawn := Vector3(0, 0, 20.5) if impact == "front" else Vector3(10.2, 0, -7)
		car.sim.reset(spawn)
		for i in 120: car.sim.advance(1.0 / 60.0)
		var impulse := Vector3(0, 0, 916.0 * 16.0) if impact == "front" else Vector3(916.0 * 16.0, 0, 0)
		car.sim.apply_impulse(impulse)
		for i in 180: car.sim.advance(1.0 / 60.0)
		check(car.sim.damage() > 0.001, impact + " impact produces real damage")
		var reverse_impulse := Vector3(0, 0, -916.0 * 3.0) if impact == "front" else Vector3(-916.0 * 3.0, 0, 0)
		car.sim.apply_impulse(reverse_impulse)
		for i in 90: car.sim.advance(1.0 / 60.0)
		car.view.set_state(car.sim.positions(), true, car.sim.velocities())
		car.view.set_damage(car.sim.damage())
		car.view._process(0.2)
		check(car.view.deformation_active, impact + " impact is mapped to the rendered car")
		center = car.view.center() + Vector3.UP * 0.6
		front = car.view.forward()
		right = Vector3(front.z, 0, -front.x).normalized()
		scene.camera.position = center + front * 4.6 + right * 2.9 + Vector3.UP * 1.5 if impact == "front" else center + right * 5.3 + Vector3.UP * 1.7
		scene.camera.look_at(center)
		await capture("07-front-impact" if impact == "front" else "08-side-impact")
	# Exercise each additional imported body against the real native wall.
	# A vertex must move, then reset must restore its original mesh resource.
	for kind in [1, 2]:
		car.sim.set_variant(kind)
		car.sim.reset(Vector3(0, 0, 20.0))
		car.view.set_variant(kind)
		for wheel in car.view.wheel_instances:
			check(wheel.get_child_count() > 0, "variant %d has four rendered wheels" % kind)
		check(car.view.deform_parts.size() > 3, "variant %d has separate deformable panels" % kind)
		for i in 120: car.sim.advance(1.0 / 60.0)
		car.sim.apply_impulse(Vector3(0, 0, 18000))
		for i in 180: car.sim.advance(1.0 / 60.0)
		car.view.set_state(car.sim.positions(), true, car.sim.velocities())
		car.view.set_damage(car.sim.damage())
		car.view._process(0.2)
		check(car.sim.damage() > 0.001 and car.view.deformation_active, "variant %d impact deforms body" % kind)
		var max_vertex_delta := 0.0
		for part in car.view.deform_parts:
			var original: PackedVector3Array = part.source.arrays[Mesh.ARRAY_VERTEX]
			var deformed: PackedVector3Array = part.instance.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
			for i in original.size(): max_vertex_delta = maxf(max_vertex_delta, original[i].distance_to(deformed[i]))
		check(max_vertex_delta > 0.001, "variant %d actual vertices moved" % kind)
		car.sim.reset(Vector3(0, 0, -8))
		car.view.set_damage(0.0)
		car.view._process(0.2)
		for part in car.view.deform_parts: check(part.instance.mesh == part.source.mesh, "variant repair restores mesh")
		for i in 180: car.sim.advance(1.0 / 60.0)
		car.view.set_state(car.sim.positions(), true, car.sim.velocities())
		car.view._process(0.2)
		center = car.view.center() + Vector3.UP * 0.6
		front = car.view.forward()
		right = Vector3(front.z, 0, -front.x).normalized()
		scene.camera.position = center + front * 5.2 + right * 3.3 + Vector3.UP * 1.7
		scene.camera.look_at(center)
		await capture("11-coupe-driving" if kind == 1 else "12-pickup-driving")
	scene.set_physics_process(true)
	scene.set_process(true)
	scene.leave_game()
	scene.queue_free()
	await process_frame
	if failures == 0: print("Graphical driving and deformation smoke test passed")
	quit(1 if failures else 0)
